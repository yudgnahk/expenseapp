import Core
import Foundation
import GRDB

/// Shared conventions for every table, mirroring the plan's data model:
/// snake_case columns, UUIDv7 ids stored as lowercase text, UTC dates,
/// and created_at / updated_at / deleted_at / version on every row so sync
/// (planned for 1.1) can merge without a schema change.
public protocol AppRecord: Codable, Sendable, FetchableRecord, PersistableRecord, Identifiable where ID == UUID {}

extension AppRecord {
    public static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
    public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { .convertToSnakeCase }
    public static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy { .lowercaseString }
}

extension UUID {
    /// How ids are stored. Use it in SQL and `filter` calls: GRDB's `fetchOne(key:)`
    /// would compare against a 16-byte blob, not the lowercase text the records write.
    public var databaseText: String { uuidString.lowercased() }
}

public enum TransactionKind: String, Codable, Sendable, CaseIterable {
    case expense, income, transfer
}

/// Where a transaction came from. Same values as `kind` in POST /v1/parse, plus manual.
public enum TransactionSource: String, Codable, Sendable, CaseIterable {
    case manual, text, voice, receipt, screenshot, notification, applepay
}

public struct TransactionRecord: AppRecord, Hashable {
    public static let databaseTableName = "transactions"

    public var id: UUID
    public var kind: TransactionKind
    /// Integer minor units; never a Double. See `Money`.
    public var amountMinor: Int64
    public var currency: String
    /// Stored in UTC; `timeZone` keeps the zone the user was in, for display.
    public var occurredAt: Date
    public var timeZone: String
    public var categoryId: UUID?
    public var paymentMethodId: UUID?
    public var merchant: String?
    public var note: String?
    public var source: TransactionSource
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int

    public init(id: UUID = UUIDv7.make(), kind: TransactionKind = .expense, money: Money,
                occurredAt: Date = Date(), timeZone: TimeZone = .current,
                categoryId: UUID? = nil, paymentMethodId: UUID? = nil,
                merchant: String? = nil, note: String? = nil, source: TransactionSource = .manual,
                now: Date = Date()) {
        self.id = id
        self.kind = kind
        self.amountMinor = money.minor
        self.currency = money.currency.code
        self.occurredAt = occurredAt
        self.timeZone = timeZone.identifier
        self.categoryId = categoryId
        self.paymentMethodId = paymentMethodId
        self.merchant = merchant
        self.note = note
        self.source = source
        self.createdAt = now
        self.updatedAt = now
        self.deletedAt = nil
        self.version = 1
    }

    public var money: Money? {
        Currency(code: currency).map { Money(minor: amountMinor, currency: $0) }
    }
}

public struct CategoryRecord: AppRecord, Hashable {
    public static let databaseTableName = "categories"

    public var id: UUID
    /// Set for the built-in categories ("food", "coffee"…), shared with the server.
    public var systemKey: String?
    public var kind: TransactionKind
    /// Nil for a built-in category the user has not renamed: show its localized name.
    public var name: String?
    public var icon: String
    public var color: String
    public var sortOrder: Int
    public var isArchived: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int
}

public enum PaymentMethodKind: String, Codable, Sendable, CaseIterable {
    case cash, card, bank, ewallet
}

public struct PaymentMethodRecord: AppRecord, Hashable {
    public static let databaseTableName = "payment_methods"

    public var id: UUID
    public var name: String
    public var kind: PaymentMethodKind
    public var last4: String?
    public var currency: String
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int
}

public struct AttachmentRecord: AppRecord, Hashable {
    public static let databaseTableName = "attachments"

    public var id: UUID
    public var transactionId: UUID
    /// receipt or screenshot. The file itself lives in the app container, not in SQLite.
    public var kind: String
    public var fileName: String
    public var mimeType: String
    public var byteSize: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int
}

/// "When the merchant looks like X, use category Y": learned from the user's corrections.
public struct MerchantRuleRecord: AppRecord, Hashable {
    public static let databaseTableName = "merchant_rules"

    public var id: UUID
    public var pattern: String
    public var categoryId: UUID?
    public var paymentMethodId: UUID?
    public var hitCount: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var version: Int
}

/// Cached daily exchange rate from GET /v1/fx. The rate is a decimal string to avoid float error.
public struct FXRateRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "fx_rates"
    public static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
    public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { .convertToSnakeCase }

    public var base: String
    public var quote: String
    /// yyyy-MM-dd
    public var day: String
    public var rate: String
    public var fetchedAt: Date
}

/// Small key/value settings (primary currency, onboarding done…). Secrets go in the Keychain, never here.
public struct SettingRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "settings"
    public static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
    public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { .convertToSnakeCase }

    public var key: String
    public var value: String
    public var updatedAt: Date
}
