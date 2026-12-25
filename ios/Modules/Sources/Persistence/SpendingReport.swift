import Foundation
import GRDB

/// One expense, with only what the reports need.
public struct SpendingEntry: Sendable, Equatable {
    public var occurredAt: Date
    public var amountMinor: Int64
    public var currency: String
    public var categoryId: UUID?

    public init(occurredAt: Date, amountMinor: Int64, currency: String, categoryId: UUID? = nil) {
        self.occurredAt = occurredAt
        self.amountMinor = amountMinor
        self.currency = currency
        self.categoryId = categoryId
    }
}

/// Which month the reports show, and the row of months around it. Dates are the first instant of a month.
public struct ReportMonths: Sendable, Equatable {
    public static let count = 6

    public private(set) var selected: Date
    public private(set) var last: Date
    private var current: Date
    /// The report and its calendar grid must use the same one.
    public let calendar: Calendar

    public init(now: Date, calendar: Calendar) {
        let month = calendar.dateInterval(of: .month, for: now)?.start ?? now
        self.calendar = calendar
        current = month
        selected = month
        last = month
    }

    /// The months in the chart, oldest first.
    public var all: [Date] { (0..<Self.count).map { month(last, plus: $0 - Self.count + 1) } }
    /// Everything the chart covers.
    public var interval: DateInterval { DateInterval(start: all[0], end: month(last, plus: 1)) }
    public var selectedInterval: DateInterval { DateInterval(start: selected, end: month(selected, plus: 1)) }
    public var canGoForward: Bool { selected < current }

    /// Moves by whole months, not past the current one. The row of months moves only when it has to.
    public mutating func move(by months: Int) { select(month(selected, plus: months)) }

    public mutating func select(_ day: Date) {
        guard let start = calendar.dateInterval(of: .month, for: day)?.start else { return }
        selected = min(start, current)
        if selected > last { last = selected }
        if selected < all[0] { last = month(selected, plus: Self.count - 1) }
    }

    /// Call when the screen or the app comes back: a new month may have begun, or the user has travelled
    /// to another time zone. Stays on a past month the user picked.
    public mutating func refresh(now: Date, calendar: Calendar) {
        if calendar != self.calendar {
            var updated = ReportMonths(now: now, calendar: calendar)
            // The middle of a month is in that month in every time zone; its first instant is not.
            if selected != current { updated.select(selectedInterval.start.addingTimeInterval(selectedInterval.duration / 2)) }
            self = updated
            return
        }
        guard let month = calendar.dateInterval(of: .month, for: now)?.start, month != current else { return }
        let wasCurrent = selected == current
        current = month
        if wasCurrent || selected > current { select(month) }
    }

    private func month(_ start: Date, plus months: Int) -> Date {
        calendar.date(byAdding: .month, value: months, to: start) ?? start
    }
}

/// Spending in one currency: per month, and per category and day of the selected month.
/// Other currencies are only listed in `otherCurrencies`; without exchange rates they can't be added.
public struct SpendingReport: Sendable, Equatable {
    public struct Month: Sendable, Equatable, Identifiable {
        public let start: Date
        public let minor: Int64
        public var id: Date { start }
    }

    public struct Category: Sendable, Equatable, Identifiable {
        /// Nil for entries without a category.
        public let id: UUID?
        public let minor: Int64
        /// Part of the month's spending, 0 to 1.
        public let share: Double
    }

    public struct Day: Sendable, Equatable {
        public let minor: Int64
        /// 1 (among the lowest quarter of days with spending) to 4 (among the highest).
        public let level: Int
    }

    public let currency: String
    public let months: [Month]
    /// Largest first.
    public let categories: [Category]
    /// By the start of the day. Days without spending are missing.
    public let days: [Date: Day]
    /// The selected month's spending.
    public let total: Int64
    /// The selected month's spending in every other currency.
    public let otherCurrencies: [String: Int64]

    public init(entries: [SpendingEntry], months: ReportMonths, currency: String) {
        var perMonth: [Date: Int64] = [:]
        var perCategory: [UUID?: Int64] = [:]
        var perDay: [Date: Int64] = [:]
        var others: [String: Int64] = [:]
        let selected = months.selectedInterval
        let starts = months.all
        let end = months.interval.end
        for e in entries {
            let isSelected = e.occurredAt >= selected.start && e.occurredAt < selected.end
            guard e.currency == currency else {
                if isSelected { others[e.currency, default: 0] += e.amountMinor }
                continue
            }
            if e.occurredAt < end, let month = starts.last(where: { $0 <= e.occurredAt }) {
                perMonth[month, default: 0] += e.amountMinor
            }
            guard isSelected else { continue }
            perCategory[e.categoryId, default: 0] += e.amountMinor
            perDay[months.calendar.startOfDay(for: e.occurredAt), default: 0] += e.amountMinor
        }

        let total = perCategory.values.reduce(0, +)
        self.currency = currency
        self.total = total
        self.months = starts.map { Month(start: $0, minor: perMonth[$0] ?? 0) }
        categories = perCategory
            .map { Category(id: $0.key, minor: $0.value, share: Double($0.value) / Double(max(total, 1))) }
            .sorted { ($0.minor, $1.id?.uuidString ?? "") > ($1.minor, $0.id?.uuidString ?? "") }
        otherCurrencies = others

        // By rank, not by size: one day with the rent would leave all others equally pale.
        let sorted = perDay.values.sorted()
        days = perDay.mapValues { minor in
            let upTo = sorted.lastIndex { $0 <= minor }.map { $0 + 1 } ?? sorted.count
            return Day(minor: minor, level: max(1, (upTo * 4 + sorted.count - 1) / sorted.count))
        }
    }

    /// The days of a month in rows of seven, starting on the calendar's first weekday. Nil fills the first row.
    public static func calendarCells(for month: DateInterval, calendar: Calendar) -> [Date?] {
        let blanks = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var cells = [Date?](repeating: nil, count: blanks)
        var day = month.start
        while day < month.end {
            cells.append(day)
            // Not `+ 24 h`: a day with a clock change is shorter or longer.
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = calendar.startOfDay(for: next)
        }
        return cells
    }
}

extension TransactionStore {
    /// Every expense in the interval, in all currencies, now and after each change.
    public func observeSpending(in interval: DateInterval) -> AsyncValueObservation<[SpendingEntry]> {
        ValueObservation
            .tracking { db in try Self.fetchSpending(db, in: interval) }
            .removeDuplicates()
            .values(in: database.writer)
    }

    static func fetchSpending(_ db: Database, in interval: DateInterval) throws -> [SpendingEntry] {
        // The same rows as `expenseTotals`, so the reports and Overview agree.
        try Row.fetchAll(db, sql: """
            SELECT occurred_at, amount_minor, currency, category_id
            FROM transactions
            WHERE kind = 'expense' AND deleted_at IS NULL AND merged_into_id IS NULL
              AND occurred_at >= ? AND occurred_at < ?
            """, arguments: [interval.start, interval.end]
        ).map { row in
            SpendingEntry(
                occurredAt: row["occurred_at"], amountMinor: row["amount_minor"], currency: row["currency"],
                categoryId: (row["category_id"] as String?).flatMap(UUID.init(uuidString:))
            )
        }
    }
}
