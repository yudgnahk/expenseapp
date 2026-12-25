import AutoLog
import BankNotifications
import Core
import Foundation
import Persistence
@preconcurrency import UserNotifications

/// Turns the reminder plan into local notifications. Nothing leaves the phone.
public enum CardReminderScheduler {
    /// iOS keeps at most 64 pending notifications for an app.
    private static let limit = 40

    /// Asks once; iOS remembers the answer.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func isAllowed() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
    }

    /// Replaces every card reminder with the current plan, so a paid statement stops reminding.
    public static func refresh(database: AppDatabase, now: Date = Date(), timeZone: TimeZone = .current) async throws {
        try await queue.run { try await replaceAll(database: database, now: now, timeZone: timeZone) }
    }

    private static let queue = InOrder()

    /// The app and an intent may refresh at once; one after the other, the last one sees the newest statements.
    private actor InOrder {
        private var last: Task<Void, any Error>?

        func run(_ work: @escaping @Sendable () async throws -> Void) async throws {
            let previous = last
            let task = Task { _ = await previous?.result; try await work() }
            last = task
            try await task.value
        }
    }

    private static func replaceAll(database: AppDatabase, now: Date, timeZone: TimeZone) async throws {
        let open = try await CardStore(database: database).open(now: now, timeZone: timeZone)
        let center = UNUserNotificationCenter.current()

        let planned = Array(ReminderPlan.reminders(for: open, now: now, timeZone: timeZone).prefix(limit))
        let stale = await center.pendingNotificationRequests().map(\.identifier).filter { id in
            id.hasPrefix(ReminderPlan.idPrefix) && !planned.contains { $0.id == id }
        }
        center.removePendingNotificationRequests(withIdentifiers: stale)

        let stillOpen = open.map { ReminderPlan.idPrefix + $0.id.databaseText }
        let settled = await center.deliveredNotifications().map(\.request.identifier).filter { id in
            id.hasPrefix(ReminderPlan.idPrefix) && !stillOpen.contains { id.hasPrefix($0) }
        }
        center.removeDeliveredNotifications(withIdentifiers: settled)

        guard await isAllowed() else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Adding with an id that is already waiting replaces it, so there is no moment without a reminder.
        for reminder in planned {
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try await center.add(UNNotificationRequest(identifier: reminder.id, content: content(for: reminder), trigger: trigger))
        }
    }

    private static func content(for reminder: CardReminder) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        let card = reminder.open.displayName
        content.title = switch reminder.daysLeft {
        case 0: String(format: L("reminder.title.today"), card)
        case 1: String(format: L("reminder.title.tomorrow"), card)
        default: String(format: L("reminder.title.days"), card, reminder.daysLeft)
        }
        var lines = [reminder.open.amountText]
        if reminder.open.statement.needsReview { lines.append(L("reminder.unconfirmed")) }
        content.body = lines.joined(separator: " ")
        content.sound = .default
        return content
    }
}

extension OpenStatement {
    /// "My Visa", or "HSBC ••1234" until the user has named the card.
    var displayName: String {
        if let cardName { return cardName }
        let app = statement.sourceApp ?? ""
        let digits = statement.cardLast4.map { "••\($0)" } ?? ""
        let name = [app, digits].filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? L("cards.unnamed") : name
    }

    var amountText: String {
        let left = remaining?.formatted() ?? ""
        guard let minimumLeft else { return String(format: L("cards.left"), left) }
        return String(format: L("cards.leftWithMinimum"), left, minimumLeft.formatted())
    }

    /// The due day as a date for display.
    var dueDate: Date? { dueDay?.date(hour: 12, in: .current) }

    var isOverdue: Bool { (dueDay.map { CalendarDay(Date(), in: .current).description > $0.description }) ?? false }
}
