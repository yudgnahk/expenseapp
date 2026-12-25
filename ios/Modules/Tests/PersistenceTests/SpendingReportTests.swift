import Core
import Foundation
import Testing
@testable import Persistence

@Suite struct SpendingReportTests {
    static let calendar = HistoryQueryTests.calendar
    static let food = UUID(), coffee = UUID()

    static func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        HistoryQueryTests.day(y, m, d, h, min)
    }

    static func entry(_ date: Date, _ minor: Int64, _ currency: String = "VND", _ category: UUID? = nil) -> SpendingEntry {
        SpendingEntry(occurredAt: date, amountMinor: minor, currency: currency, categoryId: category)
    }

    static func report(_ entries: [SpendingEntry], currency: String = "VND") -> SpendingReport {
        SpendingReport(entries: entries, months: ReportMonths(now: day(2026, 12, 25), calendar: calendar), currency: currency)
    }

    @Test func neverAddsCurrenciesTogether() {
        let entries = [
            Self.entry(Self.day(2026, 12, 3), 35_000, "VND", Self.coffee),
            Self.entry(Self.day(2026, 12, 3), 450, "NZD", Self.coffee),
            Self.entry(Self.day(2026, 12, 4), 1_250, "USD"),
            Self.entry(Self.day(2026, 11, 4), 999, "USD"),
        ]
        let vnd = Self.report(entries)
        #expect(vnd.total == 35_000)
        #expect(vnd.categories.map(\.minor) == [35_000])
        #expect(vnd.days.values.map(\.minor) == [35_000])
        #expect(vnd.months.last?.minor == 35_000)
        // Only the selected month's.
        #expect(vnd.otherCurrencies == ["NZD": 450, "USD": 1_250])
        #expect(Self.report(entries, currency: "NZD").total == 450)
    }

    @Test func sixMonthsWithGapsAsZero() {
        let report = Self.report([
            Self.entry(Self.day(2026, 12, 1, 0, 0), 1),
            Self.entry(Self.day(2026, 11, 30, 23, 59), 2),
            Self.entry(Self.day(2026, 7, 1), 3),
        ])
        #expect(report.months.map(\.minor) == [3, 0, 0, 0, 2, 1])
        #expect(report.months.first?.start == Self.day(2026, 7, 1, 0))
        #expect(report.total == 1)
    }

    @Test func categoriesLargestFirstWithShares() {
        let report = Self.report([
            Self.entry(Self.day(2026, 12, 1), 100, "VND", Self.coffee),
            Self.entry(Self.day(2026, 12, 2), 200, "VND", Self.food),
            Self.entry(Self.day(2026, 12, 3), 100, "VND", Self.food),
            Self.entry(Self.day(2026, 12, 3), 600),
        ])
        #expect(report.categories.map(\.id) == [nil, Self.food, Self.coffee])
        #expect(report.categories.map(\.share) == [0.6, 0.3, 0.1])
    }

    @Test func dayLevelsGoByRank() {
        let report = Self.report([
            Self.entry(Self.day(2026, 12, 1), 10), Self.entry(Self.day(2026, 12, 2), 20),
            Self.entry(Self.day(2026, 12, 3), 30), Self.entry(Self.day(2026, 12, 4), 5_000_000),
            // Late evening still belongs to its own day.
            Self.entry(Self.day(2026, 12, 1, 23, 59), 1),
        ])
        #expect(report.days[Self.day(2026, 12, 1, 0)] == .init(minor: 11, level: 1))
        #expect((1...4).map { report.days[Self.day(2026, 12, $0, 0)]?.level } == [1, 2, 3, 4])
        #expect(report.days[Self.day(2026, 12, 5, 0)] == nil)
    }

    @Test func emptyMonth() {
        let report = Self.report([])
        #expect(report.total == 0)
        #expect(report.categories.isEmpty)
        #expect(report.months.count == 6)
    }

    @Test func movingBetweenMonths() {
        var months = ReportMonths(now: Self.day(2026, 12, 25), calendar: Self.calendar)
        #expect(!months.canGoForward)
        months.move(by: 1)
        #expect(months.selected == Self.day(2026, 12, 1, 0))
        months.move(by: -5)
        // Still in the row, which stays where it is.
        #expect(months.selected == Self.day(2026, 7, 1, 0))
        #expect(months.last == Self.day(2026, 12, 1, 0))
        months.move(by: -1)
        #expect(months.all.first == Self.day(2026, 6, 1, 0))
        #expect(months.last == Self.day(2026, 11, 1, 0))
        months.select(Self.day(2026, 12, 9))
        #expect(months.last == Self.day(2026, 12, 1, 0))
    }

    @Test func newMonthWhileTheAppIsOpen() {
        var months = ReportMonths(now: Self.day(2026, 12, 31, 23), calendar: Self.calendar)
        months.refresh(now: Self.day(2027, 1, 1, 0, 1), calendar: Self.calendar)
        #expect(months.selected == Self.day(2027, 1, 1, 0))
        months.move(by: -2)
        months.refresh(now: Self.day(2027, 2, 1), calendar: Self.calendar)
        #expect(months.selected == Self.day(2026, 11, 1, 0))
        #expect(months.canGoForward)
    }

    @Test(arguments: ["Pacific/Auckland", "America/Los_Angeles"])
    func travellingKeepsTheMonthAndMovesTheDays(zone: String) throws {
        var abroad = Self.calendar
        abroad.timeZone = try #require(TimeZone(identifier: zone))
        let now = Self.day(2026, 12, 25)
        var months = ReportMonths(now: now, calendar: Self.calendar)
        months.move(by: -7)
        months.refresh(now: now, calendar: abroad)
        #expect(months.selected == abroad.date(from: DateComponents(year: 2026, month: 5, day: 1)))
        #expect(months.all.contains(months.selected))
        #expect(months.canGoForward)

        // Every cell of the grid finds its day in the report.
        let noon = try #require(abroad.date(from: DateComponents(year: 2026, month: 5, day: 31, hour: 12)))
        let report = SpendingReport(entries: [Self.entry(noon, 7)], months: months, currency: "VND")
        let cells = SpendingReport.calendarCells(for: months.selectedInterval, calendar: months.calendar)
        #expect(cells.last.flatMap { $0 }.flatMap { report.days[$0] }?.minor == 7)

        // On the current month it stays there.
        months = ReportMonths(now: now, calendar: Self.calendar)
        months.refresh(now: now, calendar: abroad)
        #expect(months.selected == abroad.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        #expect(!months.canGoForward)
    }

    @Test func calendarStartsOnTheFirstWeekday() {
        // December 1, 2026 is a Tuesday.
        let months = ReportMonths(now: Self.day(2026, 12, 25), calendar: Self.calendar)
        var calendar = Self.calendar
        calendar.firstWeekday = 2
        var cells = SpendingReport.calendarCells(for: months.selectedInterval, calendar: calendar)
        #expect(cells.count == 32)
        #expect(cells[0] == nil)
        #expect(cells[1] == Self.day(2026, 12, 1, 0))
        calendar.firstWeekday = 1
        cells = SpendingReport.calendarCells(for: months.selectedInterval, calendar: calendar)
        #expect(cells.prefix(2).allSatisfy { $0 == nil })
        #expect(cells.last == Self.day(2026, 12, 31, 0))
    }

    @Test(arguments: [(2026, 4, 30), (2026, 9, 30)])
    func calendarKeepsEveryDayAcrossClockChanges(year: Int, month: Int, days: Int) throws {
        // New Zealand changes its clocks on April 5 and September 27, 2026.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
        let middle = try #require(calendar.date(from: DateComponents(year: year, month: month, day: 15)))
        let months = ReportMonths(now: middle, calendar: calendar)
        let cells = SpendingReport.calendarCells(for: months.selectedInterval, calendar: calendar).compactMap { $0 }
        #expect(cells.map { calendar.component(.day, from: $0) } == Array(1...days))
        #expect(cells.allSatisfy { $0 == calendar.startOfDay(for: $0) })
    }

    @Test func readsOnlySpendingAndAgreesWithOverview() async throws {
        let (store, ids) = try await HistoryQueryTests.filledStore()
        let months = ReportMonths(now: Self.day(2026, 12, 25), calendar: Self.calendar)
        var updates = store.observeSpending(in: months.interval).makeAsyncIterator()
        let entries = try #require(try await updates.next())
        #expect(entries.count == 4)
        let report = SpendingReport(entries: entries, months: months, currency: "VND")
        #expect(Set(report.categories.map(\.id)) == [ids["coffee"], ids["food"]])
        let overview = try await store.expenseTotals(from: months.selectedInterval.start, to: months.selectedInterval.end)
        #expect(overview == ["VND": report.total].merging(report.otherCurrencies) { a, _ in a })
    }
}
