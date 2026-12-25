import BankNotifications
import Core
import Foundation
import GRDB
import Persistence

/// Credit card statements and what was paid towards them.
public struct CardStore: Sendable {
    public let database: AppDatabase

    /// A repayment is often reported by the paying bank and by the card's bank, a day or two apart.
    static let sameRepaymentWindow: TimeInterval = 3 * 86_400

    public init(database: AppDatabase) { self.database = database }

    /// Statements with something left to pay, the nearest due date first. Those 60 days overdue drop out.
    public func open(now: Date = Date(), timeZone: TimeZone = .current) async throws -> [OpenStatement] {
        try await database.writer.read { db in try Self.fetchOpen(db, now: now, timeZone: timeZone) }
    }

    public func observeOpen(timeZone: TimeZone = .current) -> AsyncValueObservation<[OpenStatement]> {
        ValueObservation.tracking { db in try Self.fetchOpen(db, now: Date(), timeZone: timeZone) }.values(in: database.writer)
    }

    static func fetchOpen(_ db: Database, now: Date, timeZone: TimeZone) throws -> [OpenStatement] {
        try CardStatementRecord
            .filter(Column("deleted_at") == nil && Column("paid_at") == nil && Column("due_day") >= oldestDue(now, timeZone))
            .order(Column("due_day")).fetchAll(db)
            .map { s in
                let name = try s.paymentMethodId.flatMap { id in
                    try PaymentMethodRecord.filter(Column("id") == id.databaseText).fetchOne(db)?.name
                }
                return OpenStatement(statement: s, repaidMinor: try repaid(s.id, db), cardName: name)
            }
    }

    private static func oldestDue(_ now: Date, _ timeZone: TimeZone) -> String {
        CalendarDay(now.addingTimeInterval(-60 * 86_400), in: timeZone).description
    }

    private static func repaid(_ id: UUID, _ db: Database) throws -> Int64 {
        try CardRepaymentRecord.filter(Column("statement_id") == id.databaseText && Column("deleted_at") == nil)
            .fetchAll(db).reduce(0) { $0 + $1.amountMinor }
    }

    /// The user says it is paid, or takes that back.
    public func setPaid(_ isPaid: Bool, id: UUID, now: Date = Date()) async throws {
        try await change(id, now: now) { $0.paidAt = isPaid ? now : nil }
    }

    /// The user checked the numbers of a statement that was marked for review.
    public func confirm(id: UUID, now: Date = Date()) async throws {
        try await change(id, now: now) { $0.needsReview = false }
    }

    /// Not a statement after all.
    public func delete(id: UUID, now: Date = Date()) async throws {
        try await change(id, now: now) { $0.deletedAt = now }
    }

    private func change(_ id: UUID, now: Date, _ edit: @escaping @Sendable (inout CardStatementRecord) -> Void) async throws {
        try await database.writer.write { db in
            guard var s = try CardStatementRecord.filter(Column("id") == id.databaseText).fetchOne(db) else { return }
            edit(&s)
            s.updatedAt = now
            s.version += 1
            try s.update(db)
        }
    }

    // MARK: - From notifications

    /// Adds a statement, or updates the one already there: the same card and due date is the same statement.
    static func save(_ s: CardStatement, app: String, needsReview: Bool, now: Date, _ db: Database) throws -> UUID {
        let known = try CardStatementRecord
            .filter(Column("deleted_at") == nil && Column("due_day") == s.dueDate.description)
            .fetchAll(db)
            .first { isSameCard($0, last4: s.last4, app: app) }
        let paidAt = s.balance.minor == 0 ? now : nil
        if var known {
            let isSame = known.balanceMinor == s.balance.minor && known.currency == s.balance.currency.code
            // A second notice may correct the numbers, but one that needs a review never replaces a checked one.
            if !isSame, needsReview, !known.needsReview { return known.id }
            known.minimumMinor = s.minimum?.minor ?? known.minimumMinor
            known.statementDay = s.statementDate?.description ?? known.statementDay
            known.cardLast4 = known.cardLast4 ?? s.last4
            known.needsReview = known.needsReview && needsReview
            if !isSame {
                known.balanceMinor = s.balance.minor
                known.currency = s.balance.currency.code
                known.paidAt = try repaid(known.id, db) >= s.balance.minor ? now : nil
            }
            known.updatedAt = now
            known.version += 1
            try known.update(db)
            return known.id
        }
        var record = CardStatementRecord(
            paymentMethodId: try paymentMethod(last4: s.last4, db)?.id, sourceApp: app, cardLast4: s.last4, balance: s.balance,
            minimumMinor: s.minimum?.minor, statementDay: s.statementDate?.description, dueDay: s.dueDate.description,
            needsReview: needsReview, now: now)
        record.paidAt = paidAt
        try record.insert(db)
        return record.id
    }

    enum RepayResult: Equatable {
        case applied(UUID)
        case noOpenStatement
        /// More than one card could be meant, or it may be one repayment told twice.
        case ask
    }

    static func repay(_ p: CardPayment, app: String, at date: Date, byUser: Bool = false, _ db: Database) throws -> RepayResult {
        let open = try CardStatementRecord
            .filter(Column("deleted_at") == nil && Column("currency") == p.money.currency.code)
            .filter(Column("due_day") >= oldestDue(date, .current))
            .filter(Column("paid_at") == nil || Column("paid_at") >= date.addingTimeInterval(-sameRepaymentWindow))
            .order(Column("due_day")).fetchAll(db)
        var matching = open.filter { isSameCard($0, last4: p.last4, app: app) }
        // The paying bank often leaves the card out. With one statement open there is nothing to mix up.
        if matching.isEmpty, p.last4 == nil, open.count == 1 { matching = open }
        guard let statement = matching.first(where: { $0.paidAt == nil }) ?? matching.first else {
            return open.contains { $0.paidAt == nil } && !byUser ? .ask : .noOpenStatement
        }
        if Set(matching.map(\.cardLast4)).count > 1 { return .ask }

        let ids = matching.map(\.id.databaseText)
        let sameAmount = try CardRepaymentRecord
            .filter(ids.contains(Column("statement_id")) && Column("deleted_at") == nil && Column("amount_minor") == p.money.minor
                && Column("paid_at") >= date.addingTimeInterval(-sameRepaymentWindow))
            .fetchAll(db)
        if !byUser, let other = sameAmount.first(where: { $0.sourceApp != app }) { return .applied(other.statementId) }
        // The same bank, the same amount: a second repayment, or "received" and then "posted".
        if !byUser, !sameAmount.isEmpty { return .ask }

        try CardRepaymentRecord(statementId: statement.id, amountMinor: p.money.minor, sourceApp: app, paidAt: date, now: date).insert(db)
        if statement.paidAt == nil, try repaid(statement.id, db) >= statement.balanceMinor {
            var paid = statement
            paid.paidAt = date
            paid.updatedAt = date
            paid.version += 1
            try paid.update(db)
        }
        return .applied(statement.id)
    }

    private static func isSameCard(_ s: CardStatementRecord, last4: String?, app: String) -> Bool {
        if let a = s.cardLast4, let b = last4 { return a == b }
        return DuplicateRule.fold(s.sourceApp ?? "") == DuplicateRule.fold(app)
    }

    // MARK: - The user's own cards

    static func paymentMethod(last4: String?, _ db: Database) throws -> PaymentMethodRecord? {
        guard let last4 else { return nil }
        let found = try PaymentMethodRecord.filter(Column("deleted_at") == nil && Column("last4") == last4).fetchAll(db)
        return found.count == 1 ? found[0] : nil
    }

    static func paymentMethod(named name: String, _ db: Database) throws -> PaymentMethodRecord? {
        let wanted = DuplicateRule.fold(name).trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return nil }
        let found = try PaymentMethodRecord.filter(Column("deleted_at") == nil).fetchAll(db)
            .filter { DuplicateRule.fold($0.name) == wanted }
        return found.count == 1 ? found[0] : nil
    }
}
