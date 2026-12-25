import BankNotifications
import Core
import Foundation
import GRDB
import ImageReading
import Persistence

/// Payments found in one image, each next to what the app already holds.
public struct ImageScan: Sendable, Equatable, Identifiable {
    public enum Match: Sendable, Equatable {
        case new
        /// The app has this one already.
        case logged
        /// A row with the same amount is close, but the image does not show enough to be sure.
        case maybeLogged
    }

    public struct Item: Sendable, Equatable, Identifiable {
        public var payment: ImagePayment
        /// For each figure the payment could be.
        public var matches: [Money: Match]
        public var id: Int { payment.id }

        public func match(for money: Money?) -> Match { money.flatMap { matches[$0] } ?? .new }
        public var match: Match { match(for: payment.money) }
    }

    public let id: UUID
    public var items: [Item]
    public var isReceipt: Bool
}

/// Logs payments from a screenshot or a photo. Only the picked fields are stored: never the image, nor its text.
public struct ImageLogger: Sendable {
    public let database: AppDatabase
    public let timeZone: TimeZone

    public init(database: AppDatabase, timeZone: TimeZone = .current) {
        self.database = database
        self.timeZone = timeZone
    }

    public enum Outcome: Sendable, Equatable {
        case logged(TransactionRecord)
        /// Every payment in the image is in the app already.
        case alreadyLogged
        /// Several payments, several figures, or a doubt: the user decides.
        case choose(ImageScan)
        case nothingFound
        case oneTimeCode
    }

    /// For the shortcut: saves when there is exactly one payment and no doubt about it, and otherwise saves nothing.
    public func logIfClear(_ reading: ImageReadingResult, now: Date = Date()) async throws -> Outcome {
        switch reading {
        case .nothing: return .nothingFound
        case .oneTimeCode: return .oneTimeCode
        case .payments(let payments, let isReceipt):
            // One transaction for the check and the save, so running the shortcut twice in a row logs once.
            return try await database.writer.write { db in
                let scan = try compare(payments, isReceipt: isReceipt, now: now, db)
                if scan.items.allSatisfy({ $0.match == .logged && $0.payment.money != nil }) { return .alreadyLogged }
                guard scan.items.count == 1, let item = scan.items.first, item.payment.isSure, item.match == .new,
                      let record = try record(item.payment, source: .screenshot, now: now, db) else { return .choose(scan) }
                try record.insert(db)
                return .logged(record)
            }
        }
    }

    /// For the picker in the app: what was found, and what is in the app already.
    public func compare(_ payments: [ImagePayment], isReceipt: Bool, now: Date = Date()) async throws -> ImageScan {
        try await database.writer.read { db in try compare(payments, isReceipt: isReceipt, now: now, db) }
    }

    /// Saves what the user picked, duplicates included: they have seen the marks.
    @discardableResult
    public func save(_ payments: [ImagePayment], isReceipt: Bool, now: Date = Date()) async throws -> Int {
        try await database.writer.write { db in
            let records = try payments.compactMap { try record($0, source: isReceipt ? .receipt : .screenshot, now: now, db) }
            for record in records { try record.insert(db) }
            return records.count
        }
    }

    private func record(_ payment: ImagePayment, source: TransactionSource, now: Date, _ db: Database) throws -> TransactionRecord? {
        guard let money = payment.money else { return nil }
        let kind: TransactionKind = payment.direction == .received ? .income : .expense
        return TransactionRecord(kind: kind, money: money, occurredAt: payment.moment.date,
                                 categoryId: try MerchantRules.category(for: payment.payee, kind: kind, db),
                                 paymentMethodId: try CardStore.paymentMethod(last4: payment.last4, db)?.id, merchant: payment.payee,
                                 note: payment.note, source: source, cardLast4: payment.last4, now: now)
    }

    // MARK: - Already logged?

    private func compare(_ payments: [ImagePayment], isReceipt: Bool, now: Date, _ db: Database) throws -> ImageScan {
        var items = payments.map { ImageScan.Item(payment: $0, matches: [:]) }
        var used: Set<UUID> = []
        // Sure matches take their row first. One row stands for one payment, so two equal coffees in the image and
        // one in the app leave one to log.
        for wanted in [ImageScan.Match.logged, .maybeLogged] {
            for i in items.indices {
                let payment = items[i].payment
                for money in payment.money.map({ [$0] }) ?? payment.choices where items[i].matches[money] == nil {
                    let found = try rows(like: payment, money, db).first { row in
                        !used.contains(row.id) && match(payment, row, now: now) == wanted
                    }
                    guard let found else { continue }
                    items[i].matches[money] = wanted
                    if payment.money != nil { used.insert(found.id) }
                }
            }
        }
        return ImageScan(id: UUID(), items: items, isReceipt: isReceipt)
    }

    /// Rows with the same amount within two days, the nearest in time first.
    private func rows(like payment: ImagePayment, _ money: Money, _ db: Database) throws -> [TransactionRecord] {
        let date = payment.moment.date, kind: TransactionKind = payment.direction == .received ? .income : .expense
        return try TransactionRecord
            .filter(Column("deleted_at") == nil && Column("merged_into_id") == nil && Column("kind") == kind.rawValue
                && Column("amount_minor") == money.minor && Column("currency") == money.currency.code
                && Column("occurred_at") >= date.addingTimeInterval(-2 * 86_400)
                && Column("occurred_at") <= date.addingTimeInterval(2 * 86_400))
            .fetchAll(db)
            .sorted { abs($0.occurredAt.timeIntervalSince(date)) < abs($1.occurredAt.timeIntervalSince(date)) }
    }

    private func match(_ payment: ImagePayment, _ row: TransactionRecord, now: Date) -> ImageScan.Match {
        let gap = abs(row.occurredAt.timeIntervalSince(payment.moment.date))
        let names = [payment.payee, payment.note].compactMap { $0 }, known = [row.merchant, row.note].compactMap { $0 }
        let isAlike = names.contains { name in known.contains { DuplicateRule.looksAlike(name, $0) } }
        let isOther = !names.isEmpty && !known.isEmpty && !isAlike
        switch payment.moment.precision {
        case .minute:
            if gap <= DuplicateRule.window {
                let isOtherCard = payment.last4 != nil && row.cardLast4 != nil && payment.last4 != row.cardLast4
                // An image shows the exact minute, so two images with different times are two payments, most likely.
                let isOtherTime = (row.source == .screenshot || row.source == .receipt) && gap >= 60
                return isOther || isOtherCard || isOtherTime ? .maybeLogged : .logged
            }
            // The user types a purchase later, and another image may have shown only the day.
            let isExact = row.source == .notification || row.source == .applepay
            return !isExact && !isOther && isSameDay(row, payment) ? .maybeLogged : .new
        case .day:
            // Banks and shops write the same name differently, so another name is no proof of another payment.
            guard isSameDay(row, payment) else { return .new }
            return isAlike ? .logged : .maybeLogged
        case .unknown:
            return gap <= 86_400 ? .maybeLogged : .new
        }
    }

    private func isSameDay(_ row: TransactionRecord, _ payment: ImagePayment) -> Bool {
        CalendarDay(row.occurredAt, in: timeZone) == CalendarDay(payment.moment.date, in: timeZone)
    }
}
