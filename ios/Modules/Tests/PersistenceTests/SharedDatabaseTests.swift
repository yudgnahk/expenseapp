import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Spike 6: the app, its App Intents and its widgets each open their own connection pool
/// on the same SQLite file in the App Group. These tests stand in for those processes with
/// separate `AppDatabase` instances on one file (SQLite locks the same way in one process).
@Suite struct SharedDatabaseTests {
    static func freshDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "shared-db-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func usesWALSoReadersDoNotBlockWriters() async throws {
        let db = try AppDatabase.openShared(directory: try Self.freshDirectory())
        let mode = try await db.writer.read { db in try String.fetchOne(db, sql: "PRAGMA journal_mode") }
        #expect(mode == "wal")
    }

    /// First launch, or the first launch after an update that adds a migration,
    /// while an intent or widget starts at the same moment.
    @Test func concurrentFirstOpensMigrateOnce() async throws {
        let dir = try Self.freshDirectory()
        let opened = try await withThrowingTaskGroup(of: AppDatabase.self) { group in
            for _ in 0..<6 {
                group.addTask { try AppDatabase.openShared(directory: dir) }
            }
            var all: [AppDatabase] = []
            for try await db in group { all.append(db) }
            return all
        }
        #expect(opened.count == 6)
        for db in opened {
            let count = try await TransactionStore(database: db).categories().count
            #expect(count == DefaultCategories.all.count)
        }
    }

    /// The app saving while an Apple Pay or notification intent saves too.
    @Test func concurrentWritersFromSeparateConnectionsAllLand() async throws {
        let dir = try Self.freshDirectory()
        let app = try AppDatabase.openShared(directory: dir)
        let intent = try AppDatabase.openShared(directory: dir)
        let perWriter = 150

        let started = Date()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for db in [app, intent] {
                let store = TransactionStore(database: db)
                group.addTask {
                    for i in 0..<perWriter {
                        let t = TransactionRecord(money: Money(minor: Int64(1_000 + i), currency: .vnd), source: .applepay)
                        try await store.add([t]) // one write transaction each, like real saves
                    }
                }
            }
            // A reader polling meanwhile, like the app's live list.
            let reader = TransactionStore(database: app)
            group.addTask {
                for _ in 0..<50 { _ = try await reader.recent(limit: 20) }
            }
            try await group.waitForAll()
        }
        let elapsed = Date().timeIntervalSince(started)

        let total = try await app.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM transactions") ?? 0
        }
        #expect(total == 2 * perWriter)
        print("SPIKE6: \(2 * perWriter) writes from 2 connections + 1 reader in \(String(format: "%.2f", elapsed)) s, none lost")
    }

    /// A long write in one process (a big import) must not make another process's save fail.
    @Test func writerWaitsForALongTransactionInsteadOfFailing() async throws {
        let dir = try Self.freshDirectory()
        let app = try AppDatabase.openShared(directory: dir)
        let intent = try AppDatabase.openShared(directory: dir)

        async let longWrite: Void = app.writer.write { db in
            for i in 0..<20 {
                let t = TransactionRecord(money: Money(minor: Int64(5_000 + i), currency: .vnd))
                try t.insert(db)
            }
            Thread.sleep(forTimeInterval: 0.5) // hold the write lock
        }
        try await Task.sleep(for: .milliseconds(100))
        try await TransactionStore(database: intent).add([
            TransactionRecord(money: Money(minor: 45_000, currency: .vnd), source: .applepay),
        ])
        try await longWrite

        let total = try await intent.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM transactions") ?? 0
        }
        #expect(total == 21)
    }
}
