import Core
import Foundation
import Testing
@testable import Persistence

@Suite struct HistoryQueryTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return c
    }()

    static func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// Made-up spending in December 2026 and November 2026.
    static func filledStore() async throws -> (TransactionStore, [String: UUID]) {
        let store = TransactionStore(database: try .inMemory())
        let ids = Dictionary(uniqueKeysWithValues: try await store.categories().map { ($0.systemKey ?? "", $0.id) })
        try await store.add([
            TransactionRecord(money: Money(minor: 35_000, currency: .vnd), occurredAt: day(2026, 12, 3),
                              categoryId: ids["coffee"], note: "Cà phê sữa đá"),
            TransactionRecord(money: Money(minor: 120_000, currency: .vnd), occurredAt: day(2026, 12, 1, 0, 0),
                              categoryId: ids["food"], merchant: "Quán Đậu Nành", note: nil),
            TransactionRecord(money: Money(minor: 450, currency: .nzd), occurredAt: day(2026, 12, 5),
                              categoryId: ids["coffee"], note: "Flat white"),
            TransactionRecord(money: Money(minor: 35_000, currency: .vnd), occurredAt: day(2026, 11, 30, 23, 59),
                              merchant: "Xe ôm", source: .notification, needsReview: true, sourceApp: "Example Bank"),
            TransactionRecord(kind: .income, money: Money(minor: 9_000_000, currency: .vnd), occurredAt: day(2026, 12, 4),
                              categoryId: ids["salary"], note: "Lương"),
            TransactionRecord(kind: .transfer, money: Money(minor: 500_000, currency: .vnd), occurredAt: day(2026, 12, 4, 13),
                              note: "Chuyển sang ví"),
        ])
        return (store, ids)
    }

    static func notes(_ page: HistoryPage) -> [String] { page.transactions.map { $0.note ?? $0.merchant ?? "" } }

    @Test func emptyQueryListsEverythingNewestFirst() async throws {
        let (store, _) = try await Self.filledStore()
        let page = try await store.history(HistoryQuery(), limit: 2)
        #expect(Self.notes(page) == ["Flat white", "Chuyển sang ví"])
        #expect(page.matchCount == 6)
        #expect(page.hasMore)
        // Transfers are neither spent nor received, and currencies stay apart.
        #expect(page.spent == ["VND": 190_000, "NZD": 450])
        #expect(page.received == ["VND": 9_000_000])
    }

    @Test(arguments: [
        ("ca phe", ["Cà phê sữa đá"]),
        ("CÀ PHÊ", ["Cà phê sữa đá"]),
        ("đá cà", ["Cà phê sữa đá"]),
        ("dau nanh", ["Quán Đậu Nành"]),
        ("example", ["Xe ôm"]),
        ("ca phe grab", []),
        ("100%", []),
        ("   ", ["Flat white", "Chuyển sang ví", "Lương", "Cà phê sữa đá", "Quán Đậu Nành", "Xe ôm"]),
    ])
    func findsWordsWithoutAccents(text: String, expected: [String]) async throws {
        let (store, _) = try await Self.filledStore()
        var query = HistoryQuery()
        query.text = text
        #expect(Self.notes(try await store.history(query, limit: 50)) == expected)
    }

    @Test func findsDecomposedText() {
        #expect(searchFolded("Cà phê Đen".decomposedStringWithCanonicalMapping) == "ca phe den")
    }

    @Test func findsByShownCategoryName() async throws {
        let (store, ids) = try await Self.filledStore()
        var query = HistoryQuery()
        query.text = "ca phe"
        let coffee = try #require(ids["coffee"])
        let page = try await store.history(query, limit: 50, categoryNames: [coffee: "Cà phê"])
        #expect(Self.notes(page) == ["Flat white", "Cà phê sữa đá"])
        #expect(page.spent == ["VND": 35_000, "NZD": 450])
    }

    @Test func findsByAmountInTheSameCurrencyOnly() async throws {
        let (store, _) = try await Self.filledStore()
        var query = HistoryQuery()
        query.text = "35k"
        query.amounts = [Money(minor: 35_000, currency: .vnd)]
        #expect(Self.notes(try await store.history(query, limit: 50)) == ["Cà phê sữa đá", "Xe ôm"])
        query.text = "sua 35k"
        #expect(Self.notes(try await store.history(query, limit: 50)) == ["Cà phê sữa đá"])
        query.amounts = [Money(minor: 35_000, currency: .usd)]
        #expect(try await store.history(query, limit: 50).transactions.isEmpty)
    }

    @Test func filtersCombine() async throws {
        let (store, ids) = try await Self.filledStore()
        var query = HistoryQuery()
        query.category = .only(try #require(ids["coffee"]))
        #expect(Self.notes(try await store.history(query, limit: 50)) == ["Flat white", "Cà phê sữa đá"])
        query.currency = "VND"
        #expect(Self.notes(try await store.history(query, limit: 50)) == ["Cà phê sữa đá"])

        query = HistoryQuery()
        query.category = .uncategorized
        query.kind = .expense
        #expect(Self.notes(try await store.history(query, limit: 50)) == ["Xe ôm"])

        query = HistoryQuery()
        query.needsReviewOnly = true
        #expect(Self.notes(try await store.history(query, limit: 50)) == ["Xe ôm"])
    }

    @Test func leavesOutDeletedAndMergedRows() async throws {
        let (store, _) = try await Self.filledStore()
        let all = try await store.history(HistoryQuery(), limit: 50).transactions
        try await store.softDelete(id: try #require(all.first { $0.note == "Flat white" }).id)
        var second = try #require(all.first { $0.merchant == "Xe ôm" })
        second.mergedIntoId = all.first { $0.note == "Cà phê sữa đá" }?.id
        try await store.update(second)
        let page = try await store.history(HistoryQuery(), limit: 50)
        #expect(page.matchCount == 4)
        #expect(page.spent == ["VND": 155_000])
        #expect(try await store.currencies() == ["VND"])
    }

    @Test func monthEdgesFollowTheCalendar() async throws {
        let (store, _) = try await Self.filledStore()
        var query = HistoryQuery()
        query.kind = .expense
        let now = Self.day(2026, 12, 25)
        func notes(_ period: HistoryPeriod) async throws -> [String] {
            query.interval = period.interval(now: now, customDays: (now, now), calendar: Self.calendar)
            return Self.notes(try await store.history(query, limit: 50))
        }
        // Midnight on December 1 is December; one minute earlier is November.
        #expect(try await notes(.thisMonth) == ["Flat white", "Cà phê sữa đá", "Quán Đậu Nành"])
        #expect(try await notes(.lastMonth) == ["Xe ôm"])
        #expect(try await notes(.last3Months).count == 4)
        #expect(try await notes(.all).count == 4)
    }

    @Test func customPeriodIncludesBothDaysInEitherOrder() throws {
        let interval = try #require(HistoryPeriod.custom.interval(
            now: Date(), customDays: (Self.day(2026, 12, 5, 9), Self.day(2026, 12, 3, 20)), calendar: Self.calendar
        ))
        #expect(interval.start == Self.day(2026, 12, 3, 0))
        #expect(interval.end == Self.day(2026, 12, 6, 0))
    }

    @Test func liveListUpdatesAfterADelete() async throws {
        let (store, _) = try await Self.filledStore()
        var query = HistoryQuery()
        query.text = "flat"
        var pages = store.observeHistory(query, limit: 50).makeAsyncIterator()
        let first = try #require(try await pages.next())
        #expect(first.matchCount == 1)
        try await store.softDelete(id: try #require(first.transactions.first).id)
        #expect(try await pages.next()?.matchCount == 0)
    }

    /// Ten thousand rows is several years of heavy use.
    @Test func searchesTenThousandRowsQuickly() async throws {
        let store = TransactionStore(database: try .inMemory())
        try await store.add((0..<10_000).map {
            TransactionRecord(money: Money(minor: Int64($0 + 1), currency: .vnd), note: $0 % 100 == 0 ? "Cà phê" : "Đi chợ \($0)")
        })
        var query = HistoryQuery()
        query.text = "ca phe"
        let clock = ContinuousClock()
        let start = clock.now
        let page = try await store.history(query, limit: 100)
        print("HISTORY 10k rows: \(clock.now - start)")
        #expect(page.matchCount == 100)
        #expect(clock.now - start < .seconds(5))
    }
}
