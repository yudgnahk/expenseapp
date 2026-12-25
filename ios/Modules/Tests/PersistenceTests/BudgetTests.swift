import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Budgets per month. Every amount is made up.
@Suite struct BudgetTests {
    private static let zone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt
    private let store: TransactionStore
    init() throws { store = TransactionStore(database: try .inMemory()) }

    private static func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h)) ?? .distantPast
    }

    private func vnd(_ minor: Int64) -> Money { Money(minor: minor, currency: .vnd) }

    private func category(_ key: String) async throws -> UUID {
        try #require(try await store.categories().first { $0.systemKey == key }?.id)
    }

    @discardableResult
    private func spend(_ minor: Int64, on date: Date, _ category: UUID? = nil, _ currency: Currency = .vnd,
                       kind: TransactionKind = .expense) async throws -> TransactionRecord {
        let t = TransactionRecord(kind: kind, money: Money(minor: minor, currency: currency), occurredAt: date, categoryId: category)
        try await store.add([t])
        return t
    }

    private func set(_ minor: Int64, _ category: UUID?, on date: Date, rollsOver: Bool = false) async throws {
        try await store.setBudget(categoryId: category, money: vnd(minor), rollsOver: rollsOver, now: date, timeZone: Self.zone)
    }

    private func report(_ date: Date) async throws -> BudgetReport {
        try await store.budgetReport(now: date, timeZone: Self.zone)
    }

    @Test func countsTheWholeMonthAndOnlyItsCategory() async throws {
        let food = try await category("food"), coffee = try await category("coffee")
        // Midnight in Vietnam is still the day before in UTC.
        try await spend(100, on: Self.day(2026, 12, 1, 0), food)
        try await spend(200, on: Self.day(2026, 12, 31, 23), food)
        try await spend(400, on: Self.day(2026, 11, 30, 23), food)
        try await spend(800, on: Self.day(2026, 12, 5), coffee)
        try await spend(1_600, on: Self.day(2026, 12, 5), food, kind: .income)
        // Set late in the month: what was spent before still counts.
        try await set(1_000, food, on: Self.day(2026, 12, 25))
        let status = try #require(try await report(Self.day(2026, 12, 25)).budgets.first)
        #expect(status.spent == vnd(300))
        #expect(status.left == vnd(700))
        #expect(status.usedShare == 0.3)
    }

    @Test func leftoversMoveOnOnlyWhenAskedTo() async throws {
        let food = try await category("food"), coffee = try await category("coffee")
        try await set(1_000, food, on: Self.day(2026, 11, 3), rollsOver: true)
        try await set(1_000, coffee, on: Self.day(2026, 11, 3))
        for id in [food, coffee] { try await spend(600, on: Self.day(2026, 11, 9), id) }
        let december = try await report(Self.day(2026, 12, 2)).budgets
        #expect(december.first { $0.id.categoryId == food }?.available == vnd(1_400))
        #expect(december.first { $0.id.categoryId == coffee }?.available == vnd(1_000))
        // Nothing spent in December, so it all adds up, across the new year too.
        let january = try await report(Self.day(2027, 1, 2)).budgets
        #expect(january.first { $0.id.categoryId == food }?.available == vnd(2_400))
        #expect(january.first { $0.id.categoryId == coffee }?.carried == vnd(0))
    }

    @Test func spendingTooMuchDoesNotShrinkTheNextMonth() async throws {
        try await set(1_000, nil, on: Self.day(2026, 11, 3), rollsOver: true)
        try await spend(1_500, on: Self.day(2026, 11, 9))
        let november = try #require(try await report(Self.day(2026, 11, 30)).budgets.first)
        #expect(november.left == vnd(-500))
        #expect(november.usedShare == 1.5)
        #expect(try await report(Self.day(2026, 12, 1)).budgets.first?.available == vnd(1_000))
    }

    @Test func aNewAmountLeavesEarlierMonthsAlone() async throws {
        try await set(1_000, nil, on: Self.day(2026, 11, 3), rollsOver: true)
        try await set(5_000, nil, on: Self.day(2026, 12, 3), rollsOver: true)
        // Changed twice in one month: the last one counts.
        try await set(4_000, nil, on: Self.day(2026, 12, 4), rollsOver: true)
        #expect(try await report(Self.day(2026, 11, 30)).budgets.first?.available == vnd(1_000))
        #expect(try await report(Self.day(2026, 12, 4)).budgets.map(\.available) == [vnd(5_000)])
        // Switched off: this month no longer gets the leftovers.
        try await set(4_000, nil, on: Self.day(2026, 12, 5))
        #expect(try await report(Self.day(2026, 12, 5)).budgets.first?.available == vnd(4_000))
    }

    @Test func allSpendingAgreesWithTheReports() async throws {
        let food = try await category("food")
        try await set(1_000, nil, on: Self.day(2026, 12, 3))
        try await set(1_000, food, on: Self.day(2026, 12, 3))
        try await spend(100, on: Self.day(2026, 12, 4), food)
        try await spend(200, on: Self.day(2026, 12, 4))
        try await spend(1_250, on: Self.day(2026, 12, 4), food, .usd)
        let deleted = try await spend(4_000, on: Self.day(2026, 12, 4))
        try await store.softDelete(id: deleted.id)
        // A second report of the same purchase.
        let main = try await spend(50, on: Self.day(2026, 12, 4), food)
        var extra = TransactionRecord(money: vnd(50), occurredAt: Self.day(2026, 12, 4), categoryId: food)
        extra.mergedIntoId = main.id
        try await store.add([extra])

        let report = try await report(Self.day(2026, 12, 25))
        #expect(report.budgets.map(\.spent) == [vnd(350), vnd(150)])
        #expect(report.uncategorized == ["VND": 200])
        // Never converted, never added.
        #expect(report.otherCurrencies == ["USD": 1_250])
        let month = BudgetMonth(Self.day(2026, 12, 25), in: Self.zone).interval(in: Self.zone)
        #expect(try await store.expenseTotals(from: month.start, to: month.end)["VND"] == report.budgets.first?.spent.minor)
    }

    @Test func aDeletedBudgetIsGoneAndCanBeSetAgain() async throws {
        let food = try await category("food")
        try await set(1_000, food, on: Self.day(2026, 11, 3), rollsOver: true)
        try await set(1_000, nil, on: Self.day(2026, 11, 3))
        try await store.deleteBudget(.init(categoryId: food, currency: "VND"))
        #expect(try await report(Self.day(2026, 12, 3)).budgets.map(\.id.categoryId) == [nil])
        try await set(2_000, food, on: Self.day(2026, 12, 3), rollsOver: true)
        // A fresh start: nothing from the deleted one.
        #expect(try await report(Self.day(2026, 12, 3)).budgets.last?.available == vnd(2_000))
    }

    @Test func aBudgetSetWhileTheClockWasAheadGivesWay() async throws {
        try await set(9_000, nil, on: Self.day(2027, 3, 3))
        try await set(1_000, nil, on: Self.day(2026, 12, 3))
        #expect(try await report(Self.day(2027, 4, 3)).budgets.first?.available == vnd(1_000))
    }

    @Test func theFullestBudgetComesFirstAfterAllSpending() async throws {
        let food = try await category("food"), coffee = try await category("coffee")
        for id in [food, coffee, nil] { try await set(1_000, id, on: Self.day(2026, 12, 3)) }
        try await spend(900, on: Self.day(2026, 12, 4), coffee)
        #expect(try await report(Self.day(2026, 12, 4)).budgets.map(\.id.categoryId) == [nil, coffee, food])
    }
}

/// A new build must never cost the user an entry.
@Suite struct MigrationTests {
    /// The database of the builds before budgets, with an entry, a merge and a category the user gave a shop.
    private func oldDatabase() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v2-auto-log")
        try queue.write { db in
            let food = try #require(try CategoryRecord.filter(Column("system_key") == "food").fetchOne(db))
            let main = TransactionRecord(money: Money(minor: 45_000, currency: .vnd), categoryId: food.id,
                                         merchant: "Pho So 8", source: .applepay)
            var extra = TransactionRecord(money: Money(minor: 45_000, currency: .vnd), source: .notification, sourceApp: "Bank A")
            extra.mergedIntoId = main.id
            try main.insert(db)
            try extra.insert(db)
            try MerchantRules.remember(category: food.id, for: "Pho So 8", kind: .expense, now: Date(), db)
        }
        return queue
    }

    private func contents(_ queue: DatabaseQueue) throws -> [Set<Row>] {
        try queue.read { db in
            try ["transactions", "categories", "merchant_rules", "payment_methods", "notification_inbox", "settings"]
                .map { try Row.fetchSet(db, sql: "SELECT * FROM \($0)") }
        }
    }

    @Test func updatingKeepsEveryEntry() throws {
        let queue = try oldDatabase()
        let before = try contents(queue)
        #expect(before[0].count == 2)
        _ = try AppDatabase(queue)
        #expect(try contents(queue) == before)
        for table in ["budgets", "recurring_items", "recurring_payments"] {
            #expect(try queue.read { try $0.tableExists(table) })
        }
    }

    @Test func aBuildWithoutTheNewestMigrationKeepsThemToo() throws {
        let queue = try oldDatabase()
        // From a build newer than this one.
        try queue.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99-later')") }
        let before = try contents(queue)
        _ = try AppDatabase(queue)
        #expect(try contents(queue) == before)
    }
}
