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
    /// The inbox's name for an Apple Pay payment whose amount is missing.
    static let applePayApp = "Apple Pay"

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
            try Self.deleteOldText(now: row.receivedAt, db)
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
            try Self.deleteOldText(now: now, db)
            return try InboxRecord.filter(Column("state") == InboxRecord.State.pending.rawValue).order(Column("received_at")).fetchAll(db)
        }
        for row in pending { try await process(row) }
    }

    /// Also runs for each new notification, because the app itself may not be opened for months.
    private static func deleteOldText(now: Date, _ db: Database) throws {
        try InboxRecord.filter(Column("received_at") < now.addingTimeInterval(-keepText)).deleteAll(db)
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

    /// Writes what was read and points the inbox row at it. `byUser`: the user has said what it is, so do not ask again.
    static func save(_ result: NotificationReadResult, for row: inout InboxRecord, byUser: Bool = false, _ db: Database) throws {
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
            switch try CardStore.repay(p, app: row.app, at: row.receivedAt, byUser: byUser, db) {
            case .applied(let id): row.statementId = id
            case .ask: row.state = .unclear
            case .noOpenStatement:
                // Not an expense and nothing to clear. Kept where the user can still find it.
                if !byUser { row.state = .ignored; row.reason = "cardPayment" }
            }
        }
    }

    // MARK: - Apple Pay

    public enum ApplePayResult: Sendable, Equatable {
        /// Every field was empty: the user ran the shortcut by hand to try it. Nothing was logged.
        case connectionTest
        /// Without a shop the row is marked for the user, unless the bank's report fills it in.
        case logged(TransactionRecord)
        /// No amount the app can read, so it waits in the inbox for the user to enter it.
        case needsAmount
    }

    /// From the Wallet automation: the amount as shown ("45.000 ₫"), the shop, and the card's name.
    /// Wallet may leave any of them out; a payment is never dropped because of that.
    @discardableResult
    public func logApplePay(amount: String, merchant: String, card: String, at date: Date = Date()) async throws -> ApplePayResult {
        let amount = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let shop = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let card = card.trimmingCharacters(in: .whitespacesAndNewlines)
        if amount.isEmpty, shop.isEmpty, card.isEmpty { return .connectionTest }
        guard let money = Self.applePayAmount(amount) else {
            var row = InboxRecord(app: Self.applePayApp, title: shop, subtitle: card, body: amount, receivedAt: date)
            row.state = .unclear
            try await database.writer.write { [row] db in try row.insert(db) }
            return .needsAmount
        }
        let logged = try await database.writer.write { db in
            let method = try CardStore.paymentMethod(named: card, db)
            let record = TransactionRecord(money: money, occurredAt: date, paymentMethodId: method?.id,
                                           merchant: shop.isEmpty ? nil : shop, source: .applepay,
                                           needsReview: shop.isEmpty, cardLast4: method?.last4, now: date)
            let id = try Self.insertOnce(record, db)
            return try TransactionRecord.filter(Column("id") == id.databaseText).fetchOne(db) ?? record
        }
        return .logged(logged)
    }

    /// "45.000 ₫", "$12.50", "THB 120.00", "12,50 US$". Nil for a currency the app does not have, such as "HK$120.00":
    /// taking the bare number would log the wrong money.
    static func applePayAmount(_ text: String) -> Money? {
        let dollars = [("NZ$", "NZD"), ("US$", "USD"), ("AU$", "AUD"), ("A$", "AUD"), ("S$", "SGD")]
        for (symbol, code) in dollars where text.hasPrefix(symbol) || text.hasSuffix(symbol) {
            return RuleReader().amount(in: text.replacingOccurrences(of: symbol, with: code + " "))
        }
        if let money = RuleReader().amount(in: text) { return money }
        let isBareNumber = text.allSatisfy { $0.isNumber || $0.isWhitespace || $0 == "." || $0 == "," }
        return isBareNumber ? AmountParser.findAll(in: text, defaultCurrency: .vnd).first?.money : nil
    }

    // MARK: - One purchase, one row

    /// Saves `new`, joined to the row that already holds the same purchase when there is one.
    static func insertOnce(_ new: TransactionRecord, _ db: Database) throws -> UUID {
        var new = new
        if new.categoryId == nil { new.categoryId = try MerchantRules.category(for: new.merchant, kind: new.kind, db) }
        // Some banks write the time in another zone, so when the reports arrived counts as well.
        func isNear(_ column: String, _ date: Date) -> SQLExpression {
            (date.addingTimeInterval(-DuplicateRule.window)...date.addingTimeInterval(DuplicateRule.window)).contains(Column(column))
        }
        var near = try TransactionRecord
            .filter(Column("deleted_at") == nil && Column("merged_into_id") == nil && Column("kind") == new.kind.rawValue
                && Column("amount_minor") == new.amountMinor && Column("currency") == new.currency
                && (isNear("occurred_at", new.occurredAt) || isNear("created_at", new.createdAt)))
            .fetchAll(db)
        let groups = try near.map { row in
            [row] + (try TransactionRecord.filter(Column("merged_into_id") == row.id.databaseText).fetchAll(db))
        }
        var verdict = DuplicateRule.verdict(for: new, known: groups)
        if case .merge = verdict {
            // Joined to another report already.
        } else if let paid = try RecurringStore.paidByHand(new, db) {
            // The user marked a bill paid, and this may be the bank's report of it.
            if paid.isAlike {
                near.append(paid.entry)
                verdict = .merge(into: paid.entry.id)
            } else if verdict == .separate {
                verdict = .possible(of: paid.entry.id)
            }
        }
        switch verdict {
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
        if main.merchant == nil, let v = extra.merchant {
            main.merchant = v
            filled.append("merchant")
            // The shop was all that Apple Pay left out.
            if main.source == .applepay, main.possibleDuplicateOfId == nil { main.needsReview = false }
        } else if main.source == .notification, extra.source == .applepay, main.version == 1,
                  let v = extra.merchant, let old = main.merchant, v != old {
            // Apple Pay has the shop's own name; the bank may write "PAYOO*TIEMHOAMAI_0418". A row changed since keeps its name.
            main.merchant = v
            filled += ["merchant", MergeUndo.oldMerchant(old)]
        }
        if main.source == .notification, extra.source == .applepay, main.needsReview, main.possibleDuplicateOfId == nil {
            // Two places report the same payment, so what the bank's text left open is settled.
            main.needsReview = false
            filled.append(MergeUndo.needsReview)
        }
        if main.note == nil, let v = extra.note { main.note = v; filled.append("note") }
        if main.paymentMethodId == nil, let v = extra.paymentMethodId { main.paymentMethodId = v; filled.append("payment_method_id") }
        if main.cardLast4 == nil, let v = extra.cardLast4 { main.cardLast4 = v; filled.append("card_last4") }
        if main.categoryId == nil, main.kind == extra.kind, let v = extra.categoryId { main.categoryId = v; filled.append("category_id") }
        main.updatedAt = extra.updatedAt
        main.version += 1
        try main.update(db)
        extra.mergedIntoId = main.id
        extra.mergeFilled = filled.joined(separator: ",")
        extra.possibleDuplicateOfId = nil
    }
}

/// What `TransactionRecord.mergeFilled` holds beside the names of filled fields.
enum MergeUndo {
    static let needsReview = "needs_review"
    private static let oldMerchantKey = "old_merchant="

    /// Encoded, because a shop's name may hold the comma that separates the list.
    static func oldMerchant(_ name: String) -> String {
        oldMerchantKey + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
    }

    static func oldMerchant(in filled: Set<String>) -> String? {
        filled.first { $0.hasPrefix(oldMerchantKey) }.flatMap { String($0.dropFirst(oldMerchantKey.count)).removingPercentEncoding }
    }
}

extension IncomingNotification {
    init(_ row: InboxRecord) {
        self.init(title: row.title, subtitle: row.subtitle, body: row.body, app: row.app, receivedAt: row.receivedAt)
    }
}
