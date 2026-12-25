import BankNotifications
import Foundation
import GRDB
import Persistence

/// One local notification for a recurring item.
public struct RecurringReminder: Sendable, Hashable, Identifiable {
    /// Stable, so scheduling again replaces the reminder instead of adding a second one.
    public var id: String
    public var fireAt: Date
    public var daysLeft: Int
    public var item: RecurringItemRecord
}

public enum RecurringReminderPlan {
    public static let idPrefix = "recurring-due-"
    /// How many due days ahead are planned, in case the app stays closed.
    static let ahead = 6

    /// Starts the ids of every reminder about one due day.
    public static func idPrefix(_ item: UUID, _ due: CalendarDay) -> String { "\(idPrefix)\(item.databaseText)-\(due)-" }
}

extension RecurringStore {
    /// Every reminder still ahead of `now`, the nearest first. Paid and skipped days have none.
    public func reminders(now: Date = Date()) async throws -> [RecurringReminder] {
        try await database.writer.read { db in
            let settled = try settledDays(db)
            let today = CalendarDay(now, in: timeZone)
            return try RecurringItemRecord.filter(Column("deleted_at") == nil && Column("remind_days_before") != nil).fetchAll(db)
                .flatMap { item -> [RecurringReminder] in
                    guard let schedule = RecurringSchedule(item), let before = item.remindDaysBefore else { return [] }
                    let open = Self.open(schedule, from: schedule.firstIndex(from: today), done: settled[item.id] ?? [],
                                         count: RecurringReminderPlan.ahead)
                    return open.flatMap { due in
                        Set([before, 0]).compactMap { days in
                            guard let at = due.adding(days: -days)?.date(hour: ReminderPlan.hour, in: timeZone),
                                  at > now else { return nil }
                            return RecurringReminder(id: RecurringReminderPlan.idPrefix(item.id, due) + "\(days)", fireAt: at,
                                                     daysLeft: days, item: item)
                        }
                    }
                }
                .sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }
        }
    }
}
