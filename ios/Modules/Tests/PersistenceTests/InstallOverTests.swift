import Foundation
import GRDB
import Testing
@testable import Persistence

/// The owner installs each test build over the last one, with real entries in it.
@Suite struct InstallOverTests {
    @Test func theFirstCombinedBuildsDatabaseKeepsEveryRow() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = try install(folder)
        #expect(old["transactions"]?.count == 6 && old["merchant_rules"]?.count == 1 && old["notification_inbox"]?.count == 3)

        // Opened twice, as on the first and the second launch of the new build.
        for _ in 1...2 {
            let database = try AppDatabase.openShared(directory: folder)
            let now = try await database.writer.read { try Self.rows($0) }
            #expect(now.filter { old.keys.contains($0.key) } == old)
            let store = TransactionStore(database: database)
            #expect(try await store.recent().compactMap(\.money?.minor).sorted() == [1250, 35_000, 45_000, 2_000_000])
            #expect(try await store.paymentMethods().map(\.name) == ["Ví tiền mặt"])
        }
        let database = try AppDatabase.openShared(directory: folder)
        try await database.writer.read { db in
            #expect(try AppDatabase.migrator.hasCompletedMigrations(db))
            #expect(try db.tableExists("budgets") && db.tableExists("recurring_items"))
            try db.checkForeignKeys()
        }
    }

    /// Puts that build's database where the app looks for it, and returns every row it holds.
    private func install(_ folder: URL) throws -> [String: Set<String>] {
        let sql = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/first-combined-build.sql"), encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appending(path: "Database"), withIntermediateDirectories: true)
        var loading = Configuration()
        // The dump lists the tables by name, not in the order they point at each other.
        loading.foreignKeysEnabled = false
        let pool = try DatabasePool(path: folder.appending(path: "Database/app.sqlite").path, configuration: loading)
        defer { try? pool.close() }
        try pool.write { try $0.execute(sql: sql) }
        return try pool.read { try Self.rows($0) }
    }

    /// Without GRDB's own list of migrations, which is meant to grow.
    private static func rows(_ db: Database) throws -> [String: Set<String>] {
        let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name <> 'grdb_migrations'")
        return try Dictionary(uniqueKeysWithValues: tables.map { table in
            (table, Set(try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map(\.description)))
        })
    }
}
