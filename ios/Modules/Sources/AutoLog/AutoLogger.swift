import BankNotifications
import Core
import Foundation
import GRDB
import OnDeviceParser
import Persistence

/// Logs by itself what notifications and Apple Pay report. App Intents call this in the background,
/// often on a locked phone, so the text is stored before it is read: if iOS stops the app halfway,
/// `processPending` finishes the work the next time the app runs.
public struct AutoLogger: Sendable {
    public let database: AppDatabase
    public let reader: CombinedReader
    public let timeZone: TimeZone

    /// The same text from the same app inside this time is one notification delivered twice.
    static let repeatWindow: TimeInterval = 60
    /// How long notification text is kept.
    static let keepText: TimeInterval = 30 * 86_400

    public init(database: AppDatabase, model: (any NotificationModel)? = OnDeviceModel.current(), timeZone: TimeZone = .current) {
        self.database = database
        self.reader = CombinedReader(rules: RuleReader(timeZone: timeZone), model: model)
        self.timeZone = timeZone
    }

    // MARK: - Notifications

    /// Returns nil when nothing was stored: an empty notification, or one with a one-time code.
    @discardableResult
    public func log(_ notification: IncomingNotification) async throws -> InboxRecord? {
        guard !notification.text.isEmpty, !RuleReader.holdsOneTimeCode(notification) else { return nil }
        let new = InboxRecord(app: notification.app, title: notification.title, subtitle: notification.subtitle,
                              body: notification.body, receivedAt: notification.receivedAt)
        let stored = try await database.writer.write { db in
            var row = new
            let since = row.receivedAt.addingTimeInterval(-Self.repeatWindow)
            let isRepeat = try InboxRecord
                .filter(Column("app") == row.app && Column("title") == row.title && Column("subtitle") == row.subtitle
                    && Column("body") == row.body && Column("received_at") >= since && Column("received_at") <= row.receivedAt)
                .fetchCount(db) > 0
            if isRepeat {
                row.state = .ignored
                row.reason = "repeated"
            }
            try row.insert(db)
            return row
        }
        return stored.state == .pending ? try await process(stored) : stored
    }

    /// Reads what an earlier run stored but did not finish, and deletes text older than 30 days.
    public func processPending(now: Date = Date()) async throws {
        let pending = try await database.writer.write { db in
            try InboxRecord.filter(Column("received_at") < now.addingTimeInterval(-Self.keepText)).deleteAll(db)
            return try InboxRecord.filter(Column("state") == InboxRecord.State.pending.rawValue).order(Column("received_at")).fetchAll(db)
        }
        for row in pending { try await process(row) }
    }

    @discardableResult
    private func process(_ row: InboxRecord) async throws -> InboxRecord {
        let result = await reader.read(IncomingNotification(row))
        return try await database.writer.write { db in
            // The app and an intent may both pick up the same row; only the first one saves.
            guard var current = try InboxRecord.filter(Column("id") == row.id.databaseText).fetchOne(db),
                  current.state == .pending else { return row }
            try Self.save(result, for: &current, db)
            try current.update(db)
            return current
        }
    }

    /// Writes what was read and points the inbox row at it.
    static func save(_ result: NotificationReadResult, for row: inout InboxRecord, _ db: Database) throws {
        row.state = .done
        switch result.reading {
        case .unclear:
            row.state = .unclear
        case .ignored(let reason):
            row.state = .ignored
            row.reason = reason.rawValue
        case .transaction(let t):
            let record = TransactionRecord(
                kind: t.direction == .received ? .income : .expense, money: t.money, occurredAt: t.occurredAt,
                paymentMethodId: try CardStore.paymentMethod(last4: t.last4, db)?.id, merchant: t.merchant, note: t.note,
                source: .notification, needsReview: result.needsReview, sourceApp: row.app, cardLast4: t.last4, now: row.receivedAt)
            row.transactionId = try insertOnce(record, db)
        case .statement(let s):
            row.statementId = try CardStore.save(s, app: row.app, needsReview: result.needsReview, now: row.receivedAt, db)
        case .cardPayment(let p):
            switch try CardStore.repay(p, app: row.app, at: row.receivedAt, db) {
            case .applied(let id): row.statementId = id
            case .noOpenStatement: break
            case .whichCard: row.state = .unclear
            }
        }
    }

    // MARK: - Apple Pay

    /// From the Wallet automation: the amount as shown ("45.000 ₫"), the shop, and the card's name.
    /// Returns nil when there is no amount to log.
    @discardableResult
    public func logApplePay(amount: String, merchant: String, card: String, at date: Date = Date()) async throws -> TransactionRecord? {
        guard let money = AmountParser.findAll(in: amount, defaultCurrency: .vnd).first?.money else { return nil }
        return try await database.writer.write { db in
            let shop = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let method = try CardStore.paymentMethod(named: card, db)
            let record = TransactionRecord(money: money, occurredAt: date, paymentMethodId: method?.id,
                                           merchant: shop.isEmpty ? nil : shop, source: .applepay, cardLast4: method?.last4, now: date)
            let id = try Self.insertOnce(record, db)
            return try TransactionRecord.filter(Column("id") == id.databaseText).fetchOne(db)
        }
    }

    // MARK: - One purchase, one row

    /// Saves `new`, joined to the row that already holds the same purchase when there is one.
    static func insertOnce(_ new: TransactionRecord, _ db: Database) throws -> UUID {
        var new = new
        let near = try TransactionRecord
            .filter(Column("deleted_at") == nil && Column("merged_into_id") == nil && Column("kind") == new.kind.rawValue
                && Column("amount_minor") == new.amountMinor && Column("currency") == new.currency
                && Column("occurred_at") >= new.occurredAt.addingTimeInterval(-DuplicateRule.window)
                && Column("occurred_at") <= new.occurredAt.addingTimeInterval(DuplicateRule.window))
            .fetchAll(db)
        let groups = try near.map { row in
            [row] + (try TransactionRecord.filter(Column("merged_into_id") == row.id.databaseText).fetchAll(db))
        }
        switch DuplicateRule.verdict(for: new, known: groups) {
        case .separate:
            break
        case .possible(let id):
            new.possibleDuplicateOfId = id
            new.needsReview = true
        case .merge(let id):
            if let main = near.first(where: { $0.id == id }) { try merge(&new, into: main, db) }
        }
        try new.insert(db)
        return new.id
    }

    /// Fills what `main` lacks (the shop from Apple Pay, the account from the bank) and remembers what was filled.
    static func merge(_ extra: inout TransactionRecord, into main: TransactionRecord, _ db: Database) throws {
        var main = main
        var filled: [String] = []
        if main.merchant == nil, let v = extra.merchant { main.merchant = v; filled.append("merchant") }
        if main.note == nil, let v = extra.note { main.note = v; filled.append("note") }
        if main.paymentMethodId == nil, let v = extra.paymentMethodId { main.paymentMethodId = v; filled.append("payment_method_id") }
        if main.cardLast4 == nil, let v = extra.cardLast4 { main.cardLast4 = v; filled.append("card_last4") }
        main.updatedAt = extra.updatedAt
        main.version += 1
        try main.update(db)
        extra.mergedIntoId = main.id
        extra.mergeFilled = filled.joined(separator: ",")
        extra.possibleDuplicateOfId = nil
    }
}

extension IncomingNotification {
    init(_ row: InboxRecord) {
        self.init(title: row.title, subtitle: row.subtitle, body: row.body, app: row.app, receivedAt: row.receivedAt)
    }
}
