import Core
import Foundation
import GRDB

/// A credit card statement, read from a notification or typed in.
public struct CardStatementRecord: AppRecord, Hashable {
    public static let databaseTableName = "card_statements"

    public var id: UUID = UUIDv7.make()
    public var paymentMethodId: UUID?
    public var sourceApp: String?
    public var cardLast4: String?
    public var balanceMinor: Int64
    public var minimumMinor: Int64?
    public var currency: String
    /// yyyy-MM-dd: a due date is a day, not an instant.
    public var statementDay: String?
    public var dueDay: String
    public var paidAt: Date?
    public var needsReview: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int = 1

    public init(paymentMethodId: UUID? = nil, sourceApp: String?, cardLast4: String?, balance: Money, minimumMinor: Int64?,
                statementDay: String?, dueDay: String, needsReview: Bool, now: Date) {
        self.paymentMethodId = paymentMethodId
        self.sourceApp = sourceApp
        self.cardLast4 = cardLast4
        self.balanceMinor = balance.minor
        self.minimumMinor = minimumMinor
        self.currency = balance.currency.code
        self.statementDay = statementDay
        self.dueDay = dueDay
        self.needsReview = needsReview
        self.createdAt = now
        self.updatedAt = now
    }
}

/// Money paid towards a statement.
public struct CardRepaymentRecord: AppRecord, Hashable {
    public static let databaseTableName = "card_repayments"

    public var id: UUID = UUIDv7.make()
    public var statementId: UUID
    public var amountMinor: Int64
    public var sourceApp: String?
    public var paidAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int = 1

    public init(statementId: UUID, amountMinor: Int64, sourceApp: String?, paidAt: Date, now: Date) {
        self.statementId = statementId
        self.amountMinor = amountMinor
        self.sourceApp = sourceApp
        self.paidAt = paidAt
        self.createdAt = now
        self.updatedAt = now
    }
}

/// A notification kept on this phone for 30 days, so the user can check what was read or left out.
public struct InboxRecord: AppRecord, Hashable, Identifiable {
    public static let databaseTableName = "notification_inbox"

    public enum State: String, Codable, Sendable { case pending, unclear, ignored, done }

    public var id: UUID = UUIDv7.make()
    public var app: String
    public var title: String
    public var subtitle: String
    public var body: String
    public var receivedAt: Date
    public var state: State = .pending
    public var reason: String?
    public var transactionId: UUID?
    public var statementId: UUID?

    public init(app: String, title: String, subtitle: String, body: String, receivedAt: Date) {
        self.app = app
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.receivedAt = receivedAt
    }
}
