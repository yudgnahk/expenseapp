import Core
import Foundation
import GRDB

/// Reads and writes transactions. Deletes are soft (deleted_at) so sync can carry them later.
public struct TransactionStore: Sendable {
    public let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func add(_ transactions: [TransactionRecord]) async throws {
        try await database.writer.write { db in
            for t in transactions {
                try t.insert(db)
            }
        }
    }

    public func update(_ transaction: TransactionRecord, now: Date = Date()) async throws {
        var t = transaction
        t.updatedAt = now
        t.version += 1
        try await database.writer.write { [t] db in
            try t.update(db)
        }
    }

    public func softDelete(id: UUID, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard var t = try TransactionRecord.filter(Column("id") == id.databaseText).fetchOne(db) else { return }
            t.deletedAt = now
            t.updatedAt = now
            t.version += 1
            try t.update(db)
        }
    }

    public func recent(limit: Int = 50) async throws -> [TransactionRecord] {
        try await database.writer.read { db in
            try Self.recentRequest(limit: limit).fetchAll(db)
        }
    }

    /// Live updates for SwiftUI: `for try await list in store.observeRecent() { … }`.
    public func observeRecent(limit: Int = 50) -> AsyncValueObservation<[TransactionRecord]> {
        ValueObservation
            .tracking { db in try Self.recentRequest(limit: limit).fetchAll(db) }
            .values(in: database.writer)
    }

    /// Total spent per currency between two instants (UTC). Currencies are never mixed here;
    /// converting to the primary currency with fx_rates happens in the reports feature.
    public func expenseTotals(from start: Date, to end: Date) async throws -> [String: Int64] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT currency, SUM(amount_minor) AS total
                FROM transactions
                WHERE kind = 'expense' AND deleted_at IS NULL AND merged_into_id IS NULL
                  AND occurred_at >= ? AND occurred_at < ?
                GROUP BY currency
                """, arguments: [start, end])
            return Dictionary(uniqueKeysWithValues: rows.map { ($0["currency"] as String, $0["total"] as Int64) })
        }
    }

    public func categories() async throws -> [CategoryRecord] {
        try await database.writer.read { db in
            try CategoryRecord
                .filter(Column("deleted_at") == nil && Column("is_archived") == false)
                .order(Column("sort_order"))
                .fetchAll(db)
        }
    }

    static func recentRequest(limit: Int) -> QueryInterfaceRequest<TransactionRecord> {
        TransactionRecord
            .filter(Column("deleted_at") == nil && Column("merged_into_id") == nil)
            .order(Column("occurred_at").desc)
            .limit(limit)
    }
}
