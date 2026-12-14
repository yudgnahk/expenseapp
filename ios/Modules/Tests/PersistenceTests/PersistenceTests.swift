import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

@Suite struct PersistenceTests {
    @Test func migrationsSeedSystemCategories() async throws {
        let store = TransactionStore(database: try .inMemory())
        let categories = try await store.categories()
        #expect(categories.count == DefaultCategories.all.count)
        #expect(categories.first?.systemKey == "food")
    }

    @Test func addFetchAndSoftDelete() async throws {
        let store = TransactionStore(database: try .inMemory())
        let food = try await store.categories().first { $0.systemKey == "food" }
        let t = TransactionRecord(money: Money(minor: 35_000, currency: .vnd),
                                  categoryId: food?.id, note: "cà phê", source: .text)
        try await store.add([t])

        let recent = try await store.recent()
        #expect(recent.map(\.id) == [t.id])
        #expect(recent.first?.money == Money(minor: 35_000, currency: .vnd))

        try await store.softDelete(id: t.id)
        #expect(try await store.recent().isEmpty)
    }

    @Test func idsAreStoredAsLowercaseText() async throws {
        let db = try AppDatabase.inMemory()
        let t = TransactionRecord(money: Money(minor: 1_250, currency: .usd))
        try await TransactionStore(database: db).add([t])
        let raw = try await db.writer.read { db in
            try String.fetchOne(db, sql: "SELECT id FROM transactions")
        }
        #expect(raw == t.id.uuidString.lowercased())
    }

    @Test func totalsArePerCurrency() async throws {
        let store = TransactionStore(database: try .inMemory())
        let now = Date()
        try await store.add([
            TransactionRecord(money: Money(minor: 35_000, currency: .vnd), occurredAt: now),
            TransactionRecord(money: Money(minor: 45_000, currency: .vnd), occurredAt: now),
            TransactionRecord(money: Money(minor: 450, currency: .nzd), occurredAt: now),
        ])
        let totals = try await store.expenseTotals(from: now.addingTimeInterval(-60), to: now.addingTimeInterval(60))
        #expect(totals == ["VND": 80_000, "NZD": 450])
    }

    @Test func rejectsZeroAmount() async throws {
        let store = TransactionStore(database: try .inMemory())
        var t = TransactionRecord(money: Money(minor: 1, currency: .vnd))
        t.amountMinor = 0
        await #expect(throws: (any Error).self) { try await store.add([t]) }
    }
}
