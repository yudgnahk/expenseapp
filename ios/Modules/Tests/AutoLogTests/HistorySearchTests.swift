import Core
import Foundation
import OnDeviceParser
import Testing
@testable import Persistence

/// Search text with amounts, read by the real parser the way the History screen does it.
/// Here because this target sees both the parser and the store.
@Suite struct HistorySearchTests {
    static func query(_ text: String) -> HistoryQuery {
        var query = HistoryQuery()
        query.search(for: text, amounts: Currency.supported.flatMap { currency in
            AmountParser.findAll(in: text, defaultCurrency: currency).map { ($0.range, $0.money) }
        })
        return query
    }

    /// Made-up spending.
    static func store() async throws -> TransactionStore {
        let store = TransactionStore(database: try .inMemory())
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let rows: [(String, Int64, Currency)] = [
            ("Cà phê sữa đá", 35_000, .vnd), ("Bánh mì", 35_000, .vnd), ("Grab", 40_000, .vnd),
            ("Flat white", 450, .nzd), ("Tiền nhà", 1_000_000, .vnd), ("7-Eleven", 20_000, .vnd), ("Pin AA 35", 90_000, .vnd),
        ]
        try await store.add(rows.enumerated().map { i, row in
            TransactionRecord(money: Money(minor: row.1, currency: row.2), occurredAt: start.addingTimeInterval(Double(-i)), note: row.0)
        })
        return store
    }

    @Test(arguments: [
        ("35k", ["Cà phê sữa đá", "Bánh mì"]),
        ("35 k", ["Cà phê sữa đá", "Bánh mì"]),
        ("35 nghìn", ["Cà phê sữa đá", "Bánh mì"]),
        ("35.000đ", ["Cà phê sữa đá", "Bánh mì"]),
        ("35.000 ₫", ["Cà phê sữa đá", "Bánh mì"]),
        ("35000", ["Cà phê sữa đá", "Bánh mì"]),
        ("banh mi 35 nghìn", ["Bánh mì"]),
        ("35k banh mi", ["Bánh mì"]),
        ("1 triệu", ["Tiền nhà"]),
        // Two amounts can't both be the amount of one transaction.
        ("35k 40k", []),
        ("7-eleven", ["7-Eleven"]),
        ("7-eleven 35k", []),
        // A plain number is looked for in the words too.
        ("pin 35", ["Pin AA 35"]),
        ("4.50", ["Flat white"]),
        ("4,50", ["Flat white"]),
        ("$4.50", []),
    ])
    func findsAmounts(text: String, expected: [String]) async throws {
        let page = try await Self.store().history(Self.query(text), limit: 50)
        #expect(page.transactions.compactMap(\.note) == expected)
    }
}
