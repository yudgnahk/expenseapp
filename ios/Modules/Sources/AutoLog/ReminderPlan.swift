import BankNotifications
import Core
import Foundation
import Persistence

/// A statement that still has something to pay.
public struct OpenStatement: Sendable, Hashable, Identifiable {
    public var statement: CardStatementRecord
    public var repaidMinor: Int64
    public var cardName: String?

    public init(statement: CardStatementRecord, repaidMinor: Int64, cardName: String? = nil) {
        self.statement = statement
        self.repaidMinor = repaidMinor
        self.cardName = cardName
    }

    public var id: UUID { statement.id }
    public var remaining: Money? { money(max(0, statement.balanceMinor - repaidMinor)) }
    /// Nil when there is no minimum, or repayments already cover it.
    public var minimumLeft: Money? {
        guard let minimum = statement.minimumMinor, minimum > repaidMinor else { return nil }
        return money(minimum - repaidMinor)
    }
    public var dueDay: CalendarDay? { CalendarDay(statement.dueDay) }

    private func money(_ minor: Int64) -> Money? {
        Currency(code: statement.currency).map { Money(minor: minor, currency: $0) }
    }
}

/// One local notification to schedule.
public struct CardReminder: Sendable, Hashable, Identifiable {
    /// Stable, so scheduling again replaces the reminder instead of adding a second one.
    public var id: String
    public var fireAt: Date
    public var daysLeft: Int
    public var open: OpenStatement
}

public enum ReminderPlan {
    public static let idPrefix = "card-due-"
    /// Three days before (a bank transfer to a card can take a day or two), the day before, and the day itself.
    public static let daysBefore = [3, 1, 0]
    public static let hour = 9

    /// Every reminder still ahead of `now`. Paid statements have none.
    public static func reminders(for open: [OpenStatement], now: Date, timeZone: TimeZone) -> [CardReminder] {
        open.flatMap { item -> [CardReminder] in
            guard item.statement.paidAt == nil, let left = item.remaining, left.minor > 0,
                  let due = item.dueDay?.date(hour: hour, in: timeZone) else { return [] }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return daysBefore.compactMap { days in
                guard let at = calendar.date(byAdding: .day, value: -days, to: due), at > now else { return nil }
                return CardReminder(id: "\(idPrefix)\(item.id.databaseText)-\(days)", fireAt: at, daysLeft: days, open: item)
            }
        }.sorted { $0.fireAt < $1.fireAt }
    }
}
