import Core
import Foundation
import GRDB

/// A month of the Gregorian calendar, stored as yyyy-MM.
public struct BudgetMonth: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(_ date: Date, in timeZone: TimeZone) {
        let c = Self.calendar(timeZone).dateComponents([.year, .month], from: date)
        year = c.year ?? 2000
        month = c.month ?? 1
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return nil }
        year = parts[0]
        month = parts[1]
    }

    private init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public var description: String { String(format: "%04d-%02d", year, month) }
    var next: BudgetMonth { month == 12 ? BudgetMonth(year: year + 1, month: 1) : BudgetMonth(year: year, month: month + 1) }

    /// From its first instant to the first instant of the next month.
    public func interval(in timeZone: TimeZone) -> DateInterval {
        let start = start(in: timeZone)
        return DateInterval(start: start, end: max(start, next.start(in: timeZone)))
    }

    private func start(in timeZone: TimeZone) -> Date {
        Self.calendar(timeZone).date(from: DateComponents(year: year, month: month, day: 1)) ?? .distantPast
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    public static func < (a: BudgetMonth, b: BudgetMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }
}

/// The monthly limit of one category, or of all spending, from `fromMonth` until a later row for the same one.
public struct BudgetRecord: AppRecord, Hashable {
    public static let databaseTableName = "budgets"

    public var id: UUID = UUIDv7.make()
    /// Nil: all spending.
    public var categoryId: UUID?
    public var currency: String
    /// yyyy-MM
    public var fromMonth: String
    public var amountMinor: Int64
    public var rollsOver: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int = 1

    public init(categoryId: UUID?, money: Money, fromMonth: BudgetMonth, rollsOver: Bool, now: Date) {
        self.categoryId = categoryId
        self.currency = money.currency.code
        self.fromMonth = fromMonth.description
        self.amountMinor = money.minor
        self.rollsOver = rollsOver
        self.createdAt = now
        self.updatedAt = now
    }
}

/// How one budget stands in a month.
public struct BudgetStatus: Sendable, Hashable, Identifiable {
    public struct ID: Sendable, Hashable {
        /// Nil: all spending.
        public let categoryId: UUID?
        public let currency: String

        public init(categoryId: UUID?, currency: String) {
            self.categoryId = categoryId
            self.currency = currency
        }
    }

    public let id: ID
    /// What the user set.
    public let amount: Money
    public let rollsOver: Bool
    /// What the month before left over.
    public let carried: Money
    public let spent: Money

    public var available: Money { Money(minor: amount.minor + carried.minor, currency: amount.currency) }
    /// Below zero when more was spent than there was.
    public var left: Money { Money(minor: available.minor - spent.minor, currency: amount.currency) }
    /// Spent part of what is available. Above 1 when over.
    public var usedShare: Double { Double(spent.minor) / Double(max(available.minor, 1)) }
}

/// Every budget in one month.
public struct BudgetReport: Sendable, Equatable {
    /// All spending first, then the ones closest to their limit.
    public let budgets: [BudgetStatus]
    /// The month's spending without a category, per currency with a category budget: no such budget counts it.
    public let uncategorized: [String: Int64]
    /// The month's spending in currencies without any budget.
    public let otherCurrencies: [String: Int64]

    public static let empty = BudgetReport(BudgetData(), month: BudgetMonth(.distantPast, in: .gmt), timeZone: .gmt)

    public init(_ data: BudgetData, month: BudgetMonth, timeZone: TimeZone) {
        var spent: [BudgetStatus.ID: [BudgetMonth: Int64]] = [:]
        var uncategorized: [String: Int64] = [:]
        var perCurrency: [String: Int64] = [:]
        for entry in data.entries {
            let entryMonth = BudgetMonth(entry.occurredAt, in: timeZone)
            guard entryMonth <= month else { continue }
            spent[.init(categoryId: nil, currency: entry.currency), default: [:]][entryMonth, default: 0] += entry.amountMinor
            if let category = entry.categoryId {
                spent[.init(categoryId: category, currency: entry.currency), default: [:]][entryMonth, default: 0] += entry.amountMinor
            }
            guard entryMonth == month else { continue }
            perCurrency[entry.currency, default: 0] += entry.amountMinor
            if entry.categoryId == nil { uncategorized[entry.currency, default: 0] += entry.amountMinor }
        }

        let perBudget = Dictionary(grouping: data.budgets) { BudgetStatus.ID(categoryId: $0.categoryId, currency: $0.currency) }
        budgets = perBudget
            .compactMap { Self.status($0.key, rows: $0.value, spent: spent[$0.key] ?? [:], month: month) }
            .sorted { a, b in
                if (a.id.categoryId == nil) != (b.id.categoryId == nil) { return a.id.categoryId == nil }
                if a.usedShare != b.usedShare { return a.usedShare > b.usedShare }
                return (a.id.currency, a.id.categoryId?.uuidString ?? "") < (b.id.currency, b.id.categoryId?.uuidString ?? "")
            }
        let withCategory = Set(budgets.filter { $0.id.categoryId != nil }.map(\.id.currency))
        self.uncategorized = uncategorized.filter { withCategory.contains($0.key) }
        let known = Set(budgets.map(\.id.currency))
        otherCurrencies = perCurrency.filter { !known.contains($0.key) }
    }

    /// Walks from the budget's first month, because each month may add what the one before left over.
    private static func status(_ id: BudgetStatus.ID, rows: [BudgetRecord], spent: [BudgetMonth: Int64],
                               month: BudgetMonth) -> BudgetStatus? {
        let steps = rows.compactMap { row in BudgetMonth(row.fromMonth).map { (from: $0, row: row) } }.sorted { $0.from < $1.from }
        guard let currency = Currency(code: id.currency), var current = steps.first?.from, current <= month else { return nil }
        var left: Int64 = 0
        while true {
            guard let row = steps.last(where: { $0.from <= current })?.row else { return nil }
            // Only what is left over moves on. Spending too much does not make the next month smaller.
            let carried = row.rollsOver ? max(0, left) : 0
            let used = spent[current] ?? 0
            if current == month {
                func money(_ minor: Int64) -> Money { Money(minor: minor, currency: currency) }
                return BudgetStatus(id: id, amount: money(row.amountMinor), rollsOver: row.rollsOver,
                                    carried: money(carried), spent: money(used))
            }
            left = row.amountMinor + carried - used
            current = current.next
        }
    }
}

/// The saved budgets, and every expense since the first of them began.
public struct BudgetData: Sendable, Equatable {
    public var budgets: [BudgetRecord] = []
    public var entries: [SpendingEntry] = []

    public init(budgets: [BudgetRecord] = [], entries: [SpendingEntry] = []) {
        self.budgets = budgets
        self.entries = entries
    }
}

extension TransactionStore {
    /// What a `BudgetReport` needs, now and after each change.
    public func observeBudgets(timeZone: TimeZone = .current) -> AsyncValueObservation<BudgetData> {
        ValueObservation
            .tracking { db in try Self.fetchBudgetData(db, timeZone: timeZone) }
            .removeDuplicates()
            .values(in: database.writer)
    }

    public func budgetReport(now: Date = Date(), timeZone: TimeZone = .current) async throws -> BudgetReport {
        let data = try await database.writer.read { db in try Self.fetchBudgetData(db, timeZone: timeZone) }
        return BudgetReport(data, month: BudgetMonth(now, in: timeZone), timeZone: timeZone)
    }

    private static func fetchBudgetData(_ db: Database, timeZone: TimeZone) throws -> BudgetData {
        let budgets = try BudgetRecord.filter(Column("deleted_at") == nil).order(Column("from_month")).fetchAll(db)
        guard let first = budgets.first.flatMap({ BudgetMonth($0.fromMonth) }) else { return BudgetData() }
        let since = DateInterval(start: first.interval(in: timeZone).start, end: .distantFuture)
        return BudgetData(budgets: budgets, entries: try fetchSpending(db, in: since))
    }

    /// Sets the budget from this month on. Earlier months keep the amount they had.
    public func setBudget(categoryId: UUID?, money: Money, rollsOver: Bool,
                          now: Date = Date(), timeZone: TimeZone = .current) async throws {
        let month = BudgetMonth(now, in: timeZone)
        try await database.writer.write { db in
            let rows = try Self.budgetRows(categoryId, currency: money.currency.code, db)
            // A row for a later month exists only if the phone's clock was ahead. It would undo this choice.
            for row in rows where row.fromMonth > month.description { try Self.softDelete(row, now: now, db) }
            if var row = rows.first(where: { $0.fromMonth == month.description }) {
                row.amountMinor = money.minor
                row.rollsOver = rollsOver
                row.updatedAt = now
                row.version += 1
                try row.update(db)
            } else {
                try BudgetRecord(categoryId: categoryId, money: money, fromMonth: month, rollsOver: rollsOver, now: now).insert(db)
            }
        }
    }

    public func deleteBudget(_ id: BudgetStatus.ID, now: Date = Date()) async throws {
        try await database.writer.write { db in
            for row in try Self.budgetRows(id.categoryId, currency: id.currency, db) { try Self.softDelete(row, now: now, db) }
        }
    }

    private static func budgetRows(_ categoryId: UUID?, currency: String, _ db: Database) throws -> [BudgetRecord] {
        try BudgetRecord
            .filter(Column("deleted_at") == nil && Column("currency") == currency && Column("category_id") == categoryId?.databaseText)
            .fetchAll(db)
    }

    private static func softDelete(_ row: BudgetRecord, now: Date, _ db: Database) throws {
        var row = row
        row.deletedAt = now
        row.updatedAt = now
        row.version += 1
        try row.update(db)
    }
}
