import Core
import Foundation

public enum RecurringUnit: String, Codable, Sendable, CaseIterable {
    case week, month, year
}

/// A cost that comes back: rent, a subscription, a phone plan.
public struct RecurringItemRecord: AppRecord, Hashable {
    public static let databaseTableName = "recurring_items"

    public var id: UUID
    public var name: String
    public var amountMinor: Int64
    public var currency: String
    public var categoryId: UUID?
    public var paymentMethodId: UUID?
    public var unit: RecurringUnit
    /// 1: every month. 3: every three months.
    public var every: Int
    /// The first due day, yyyy-MM-dd.
    public var startDay: String
    /// How many days before to remind, besides the day itself. Nil: no reminders.
    public var remindDaysBefore: Int?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int = 1

    public init(id: UUID = UUIDv7.make(), name: String, money: Money, categoryId: UUID? = nil, paymentMethodId: UUID? = nil,
                unit: RecurringUnit = .month, every: Int = 1, startDay: String, remindDaysBefore: Int? = nil, now: Date = Date()) {
        self.id = id
        self.name = name
        self.amountMinor = money.minor
        self.currency = money.currency.code
        self.categoryId = categoryId
        self.paymentMethodId = paymentMethodId
        self.unit = unit
        self.every = every
        self.startDay = startDay
        self.remindDaysBefore = remindDaysBefore
        self.createdAt = now
        self.updatedAt = now
    }

    public var money: Money? {
        Currency(code: currency).map { Money(minor: amountMinor, currency: $0) }
    }
}

/// What is settled about one due day of a recurring item.
public struct RecurringPaymentRecord: AppRecord, Hashable {
    public static let databaseTableName = "recurring_payments"

    public enum State: String, Codable, Sendable {
        /// `transactionId` is the entry that paid it.
        case paid
        case skipped
        /// Still open. The user said `transactionId` was another payment, so the app does not pick that one again.
        case unmatched
    }

    public var id: UUID = UUIDv7.make()
    public var itemId: UUID
    /// yyyy-MM-dd
    public var dueDay: String
    public var state: State
    public var transactionId: UUID?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int = 1

    public init(itemId: UUID, dueDay: String, state: State, transactionId: UUID? = nil, now: Date) {
        self.itemId = itemId
        self.dueDay = dueDay
        self.state = state
        self.transactionId = transactionId
        self.createdAt = now
        self.updatedAt = now
    }
}
