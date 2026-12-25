import Core
import Foundation
import GRDB
import Testing
import WidgetData
@testable import Persistence

/// What the widgets are given. Every shop and amount is made up.
@Suite struct SnapshotTests {
    private let store: TransactionStore
    private let calendar: Calendar
    /// 25 December 2026, noon in Vietnam.
    private let now: Date

    init() throws {
        store = TransactionStore(database: try .inMemory())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        self.calendar = calendar
        now = try Date("2026-12-25T05:00:00Z", strategy: .iso8601)
    }

    private func snapshot(_ currency: Currency = .vnd, showsAmounts: Bool = true, at date: Date? = nil) throws -> SpendingSnapshot {
        try store.spendingSnapshot(currency: currency, showsAmounts: showsAmounts, now: date ?? now, calendar: calendar) {
            $0.systemKey ?? "?"
        }
    }

    private func entry(_ amount: Int64, _ date: String = "2026-12-25T03:00:00Z", _ currency: Currency = .vnd,
                       kind: TransactionKind = .expense, category: UUID? = nil) throws -> TransactionRecord {
        TransactionRecord(kind: kind, money: Money(minor: amount, currency: currency),
                          occurredAt: try Date(date, strategy: .iso8601), categoryId: category)
    }

    @Test func amountsAreCutIntoLocalDays() async throws {
        try await store.add([
            // 23:59 and 00:01 in Vietnam, both 24 December in UTC.
            entry(1, "2026-12-24T16:59:00Z"), entry(20, "2026-12-24T17:01:00Z"), entry(300),
            // Last month, and one planned for tomorrow.
            entry(4_000, "2026-11-30T16:59:00Z"), entry(50_000, "2026-12-26T03:00:00Z"),
        ])
        let s = try snapshot()
        #expect(s.days == [20_261_224: 1, 20_261_225: 320, 20_261_226: 50_000])
        #expect(s.today(at: now, calendar: calendar)?.minor == 320)
    }

    @Test func theLastWeekIsThereAtTheStartOfAMonth() async throws {
        try await store.add([entry(7, "2026-12-28T03:00:00Z"), entry(9, "2026-12-27T03:00:00Z")])
        let s = try snapshot(at: try Date("2027-01-03T05:00:00Z", strategy: .iso8601))
        #expect(s.days == [20_261_228: 7])
    }

    @Test func onlySpendingInTheMainCurrencyCounts() async throws {
        let kept = try entry(100), deleted = try entry(1_000)
        var merged = try entry(100)
        merged.mergedIntoId = kept.id
        try await store.add([kept, deleted, merged, entry(10_000, kind: .income), entry(1_250, "2026-12-25T03:00:00Z", .usd)])
        try await store.softDelete(id: deleted.id)
        #expect(try snapshot().days == [20_261_225: 100])
        #expect(try snapshot(.usd).days == [20_261_225: 1_250])
        // The same rows as the total on Overview.
        let total = try await store.expenseTotals(from: now.addingTimeInterval(-86_400), to: now)
        #expect(total["VND"] == 100)
    }

    @Test func theCategoriesUsedMostComeFirst() async throws {
        let categories = try await store.categories()
        func id(_ key: String) throws -> UUID { try #require(categories.first { $0.systemKey == key }?.id) }
        #expect(try snapshot().categories.map(\.name) == ["food", "coffee", "groceries", "transport"])

        try await store.add([
            entry(1, category: id("gifts")), entry(1, category: id("coffee")), entry(1, category: id("coffee")),
            // Too long ago, and not spending.
            entry(1, "2026-09-01T03:00:00Z", category: id("travel")), entry(1, kind: .income, category: id("salary")),
        ])
        let quick = try snapshot().categories
        #expect(quick.map(\.name) == ["coffee", "gifts", "food", "groceries"])
        #expect(quick.first?.icon == "cup.and.saucer")
        #expect(quick.first?.id == (try id("coffee")))
    }

    @Test func hidingLeavesNoTraceOfTheSpending() async throws {
        let gifts = try #require(try await store.categories().first { $0.systemKey == "gifts" }?.id)
        try await store.add([entry(987_654, category: gifts)])
        let hidden = try snapshot(showsAmounts: false)
        #expect(hidden.days == nil)
        #expect(hidden.categories.map(\.name) == ["food", "coffee", "groceries", "transport"])
    }

    @Test func makingASnapshotLeavesTheDatabaseAlone() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let saved = TransactionStore(database: try .openShared(directory: folder))
        try await saved.add([entry(100), entry(200)])
        let before = try await saved.recent()
        let changes = try await saved.database.writer.read { $0.totalChangesCount }
        let snapshot = try saved.spendingSnapshot(currency: .vnd, showsAmounts: true, now: now, calendar: calendar) { _ in "" }
        SnapshotStore(places: [GroupFile(directory: folder)]).save(snapshot)
        #expect(try await saved.recent() == before)
        #expect(try await saved.database.writer.read { $0.totalChangesCount } == changes)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Database/app.sqlite").path))
    }

    @Test func changesAreAnnounced() async throws {
        var changes = store.observeSnapshotChanges().makeAsyncIterator()
        _ = try await changes.next()
        try await store.add([entry(1)])
        #expect(try await changes.next() != nil)
    }
}
