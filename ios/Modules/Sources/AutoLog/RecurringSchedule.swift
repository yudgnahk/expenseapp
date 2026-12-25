import BankNotifications
import Foundation
import Persistence

/// The due days of a recurring item.
struct RecurringSchedule {
    let unit: RecurringUnit
    let every: Int
    let start: CalendarDay

    init?(_ item: RecurringItemRecord) {
        guard let start = CalendarDay(item.startDay), item.every > 0 else { return nil }
        self.start = start
        unit = item.unit
        every = item.every
    }

    /// Counted from the first day, not from the one before: 31 Jan, 28 Feb, 31 Mar.
    /// Nil after the last year the calendar holds.
    func dueDay(_ index: Int) -> CalendarDay? {
        switch unit {
        case .week: start.adding(days: 7 * every * index)
        case .month: start.adding(months: every * index)
        case .year: start.adding(months: 12 * every * index)
        }
    }

    /// The first due day on or after `day`.
    func firstIndex(from day: CalendarDay) -> Int {
        var index = 0
        while let due = dueDay(index), due < day { index += 1 }
        return index
    }

    /// The days on which the app itself takes an entry as paying for this due day: a little early, or late until the
    /// next one can be paid. The user may pick one from outside it.
    func window(_ index: Int) -> Range<CalendarDay>? {
        guard let due = dueDay(index), let from = due.adding(days: -lead) else { return nil }
        let end = dueDay(index + 1)?.adding(days: -lead) ?? CalendarDay(year: 2099, month: 12, day: 31) ?? due
        return from..<max(from, end)
    }

    private var lead: Int { unit == .week ? min(10, 7 * every / 2) : 10 }
}

extension CalendarDay {
    func adding(days: Int) -> CalendarDay? {
        guard let date = date(hour: 12, in: .gmt) else { return nil }
        let moved = CalendarDay(date.addingTimeInterval(TimeInterval(days) * 86_400), in: .gmt)
        return CalendarDay(year: moved.year, month: moved.month, day: moved.day)
    }

    /// The same day of a later month, or that month's last day when it is shorter.
    func adding(months: Int) -> CalendarDay? {
        let total = year * 12 + month - 1 + months
        return (0...3).lazy.compactMap { CalendarDay(year: total / 12, month: total % 12 + 1, day: day - $0) }.first
    }
}
