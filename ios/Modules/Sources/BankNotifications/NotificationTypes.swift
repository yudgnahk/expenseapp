import Core
import Foundation

/// A notification exactly as the Shortcuts automation passed it. It never leaves the phone.
public struct IncomingNotification: Codable, Sendable, Hashable {
    public var title: String
    public var subtitle: String
    public var body: String
    /// The app's name as iOS shows it, e.g. "HSBC Vietnam". May be empty.
    public var app: String
    public var receivedAt: Date

    public init(title: String = "", subtitle: String = "", body: String, app: String = "", receivedAt: Date = Date()) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.app = app
        self.receivedAt = receivedAt
    }

    /// From an action that may get the notification as one text, as separate fields, or both. The fields win: they
    /// say what is what. In one text the app's name is missing, so it is looked for in the first line.
    public init(whole: String, title: String, subtitle: String, body: String, app: String, receivedAt: Date = Date()) {
        self.init(title: title, subtitle: subtitle, body: body, app: app, receivedAt: receivedAt)
        guard text.isEmpty else { return }
        let whole = whole.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(body: whole, app: app.isEmpty ? BankName.first(in: whole) ?? "" : app, receivedAt: receivedAt)
    }

    /// Nothing came in at all: the user ran the shortcut by hand to try it.
    public var isConnectionTest: Bool {
        text.isEmpty && app.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Title, subtitle and body on separate lines.
    public var text: String {
        [title, subtitle, body]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

/// A day with no time and no zone, such as a due date.
public struct CalendarDay: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Nil when the date does not exist (31/02, month 13…).
    public init?(year: Int, month: Int, day: Int) {
        guard (2000...2099).contains(year), (1...12).contains(month), day >= 1 else { return nil }
        let isLeap = year.isMultiple(of: 4) // true for every leap year in 2000...2099
        let lengths = [31, isLeap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day <= lengths[month - 1] else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        year = c.year ?? 2000
        month = c.month ?? 1
        day = c.day ?? 1
    }

    /// Reads "2027-01-15", the form `description` writes and the database stores.
    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// The instant this day reaches `hour` in `timeZone`.
    public func date(hour: Int = 0, minute: Int = 0, in timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }

    /// Whole days from `other` to this day.
    public func days(since other: CalendarDay) -> Int {
        guard let utc = TimeZone(identifier: "UTC"), let a = other.date(in: utc), let b = date(in: utc) else { return 0 }
        return Int((b.timeIntervalSince(a) / 86_400).rounded())
    }

    public static func < (a: CalendarDay, b: CalendarDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

/// A credit card statement: what is owed and by when.
public struct CardStatement: Sendable, Hashable {
    public var last4: String?
    public var balance: Money
    public var minimum: Money?
    public var statementDate: CalendarDay?
    public var dueDate: CalendarDay

    public init(last4: String?, balance: Money, minimum: Money?, statementDate: CalendarDay?, dueDate: CalendarDay) {
        self.last4 = last4
        self.balance = balance
        self.minimum = minimum
        self.statementDate = statementDate
        self.dueDate = dueDate
    }
}

/// Money that went out or came in.
public struct NotifiedTransaction: Sendable, Hashable {
    public enum Direction: String, Sendable { case spent, received }

    public var direction: Direction
    public var money: Money
    public var merchant: String?
    public var note: String?
    public var last4: String?
    public var occurredAt: Date

    public init(direction: Direction, money: Money, merchant: String? = nil, note: String? = nil, last4: String? = nil, occurredAt: Date) {
        self.direction = direction
        self.money = money
        self.merchant = merchant
        self.note = note
        self.last4 = last4
        self.occurredAt = occurredAt
    }
}

/// Money paid towards a credit card. It is not spending: the purchases were already counted.
public struct CardPayment: Sendable, Hashable {
    public var last4: String?
    public var money: Money

    public init(last4: String?, money: Money) {
        self.last4 = last4
        self.money = money
    }
}

public enum NotificationReading: Sendable, Hashable {
    public enum IgnoreReason: String, Codable, Sendable, CaseIterable {
        /// Holds a one-time code. Never stored, never given to a model.
        case oneTimeCode
        case promotion
        /// Sign-ins, maintenance, terms, a balance on its own, or no money at all.
        case notice
        /// A payment that did not go through.
        case failedPayment
    }

    case statement(CardStatement)
    case transaction(NotifiedTransaction)
    case cardPayment(CardPayment)
    case ignored(IgnoreReason)
    /// Money is mentioned but its meaning is not clear. The user decides; nothing is guessed.
    case unclear
}

public struct NotificationReadResult: Sendable, Hashable {
    public var reading: NotificationReading
    /// True when the numbers are in the text but the reader is not sure what they mean.
    public var needsReview: Bool

    public init(_ reading: NotificationReading, needsReview: Bool = false) {
        self.reading = reading
        self.needsReview = needsReview
    }
}
