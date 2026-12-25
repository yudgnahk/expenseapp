import BankNotifications
import Core
import Foundation
import GRDB
import Persistence

/// A recurring item and the due days that are still open.
public struct RecurringStatus: Sendable, Hashable, Identifiable {
    public let item: RecurringItemRecord
    /// Before today, oldest first. Only the last few: nobody pays a bill from a year ago.
    public let overdue: [CalendarDay]
    /// The first open one from today on.
    public let next: CalendarDay?

    public var id: UUID { item.id }
    /// What to pay first.
    public var due: CalendarDay? { overdue.first ?? next }
}

/// One settled due day, for the item's history.
public struct RecurringPayment: Sendable, Hashable, Identifiable {
    public let record: RecurringPaymentRecord
    public let transaction: TransactionRecord?
    public var id: UUID { record.id }
    public var dueDay: CalendarDay? { CalendarDay(record.dueDay) }
}

/// An entry that may have paid a due day.
public struct RecurringCandidate: Sendable, Hashable, Identifiable {
    public let entry: TransactionRecord
    /// The later due day of the same item that it counts for now.
    public let paidDay: CalendarDay?
    public var id: UUID { entry.id }
}

/// Recurring costs. The app never logs one by itself: an entry pays for a due day, wherever the entry came from.
/// So a bill the bank also reports is counted once.
public struct RecurringStore: Sendable {
    public let database: AppDatabase
    public let timeZone: TimeZone

    /// Older open days are left alone.
    static let keptOverdue = 3
    /// A bank may report a payment days after the user marked it paid.
    static let reportWindow: TimeInterval = 3 * 86_400

    public init(database: AppDatabase, timeZone: TimeZone = .current) {
        self.database = database
        self.timeZone = timeZone
    }

    // MARK: - Reading

    public func statuses(now: Date = Date()) async throws -> [RecurringStatus] {
        try await database.writer.read { db in try statuses(now: now, db) }
    }

    /// Also fires for every new entry, because it may pay for something: call `settle` then.
    public func observe() -> AsyncValueObservation<[RecurringStatus]> {
        ValueObservation
            .tracking(regions: [Table(TransactionRecord.databaseTableName), Table(RecurringPaymentRecord.databaseTableName),
                                Table(RecurringItemRecord.databaseTableName)]) { db in try statuses(now: Date(), db) }
            .values(in: database.writer)
    }

    /// The nearest due day first.
    private func statuses(now: Date, _ db: Database) throws -> [RecurringStatus] {
        let settled = try settledDays(db)
        let today = CalendarDay(now, in: timeZone)
        return try RecurringItemRecord.filter(Column("deleted_at") == nil).fetchAll(db).compactMap { item in
            guard let schedule = RecurringSchedule(item) else { return nil }
            let done = settled[item.id] ?? []
            let first = schedule.firstIndex(from: today)
            let overdue = (max(0, first - Self.keptOverdue)..<first).compactMap(schedule.dueDay).filter { !done.contains($0) }
            return RecurringStatus(item: item, overdue: overdue, next: Self.open(schedule, from: first, done: done).first)
        }.sorted { a, b in
            guard let x = a.due, let y = b.due else { return a.due != nil }
            return (x, a.item.name) < (y, b.item.name)
        }
    }

    /// The next open due days, for reminders.
    static func open(_ schedule: RecurringSchedule, from first: Int, done: Set<CalendarDay>, count: Int = 1) -> [CalendarDay] {
        var days: [CalendarDay] = []
        var index = first
        while days.count < count, let due = schedule.dueDay(index) {
            if !done.contains(due) { days.append(due) }
            index += 1
        }
        return days
    }

    /// Paid with an entry that still exists, or skipped.
    func settledDays(_ db: Database) throws -> [UUID: Set<CalendarDay>] {
        let rows = try RecurringPaymentRecord.fetchAll(db, sql: """
            SELECT p.* FROM recurring_payments p LEFT JOIN transactions t ON t.id = p.transaction_id
            WHERE p.deleted_at IS NULL
              AND (p.state = 'skipped' OR (p.state = 'paid' AND t.id IS NOT NULL AND t.deleted_at IS NULL))
            """)
        return Dictionary(grouping: rows, by: \.itemId).mapValues { Set($0.compactMap { CalendarDay($0.dueDay) }) }
    }

    /// The settled due days of one item, newest first.
    public func payments(of id: UUID) async throws -> [RecurringPayment] {
        try await database.writer.read { db in
            try RecurringPaymentRecord
                .filter(Column("deleted_at") == nil && Column("item_id") == id.databaseText && Column("state") != "unmatched")
                .order(Column("due_day").desc)
                .fetchAll(db)
                .compactMap { row in
                    guard let id = row.transactionId else { return RecurringPayment(record: row, transaction: nil) }
                    return try Self.liveEntry(id, db).map { RecurringPayment(record: row, transaction: $0) }
                }
        }
    }

    // MARK: - Items

    public func save(_ item: RecurringItemRecord, now: Date = Date()) async throws {
        try await database.writer.write { db in
            var item = item
            item.updatedAt = now
            if let known = try RecurringItemRecord.filter(Column("id") == item.id.databaseText).fetchOne(db) {
                item.version = known.version + 1
                try item.update(db)
            } else {
                try item.insert(db)
            }
        }
    }

    /// Entries stay, and can pay for another item.
    public func delete(_ id: UUID, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard var item = try RecurringItemRecord.filter(Column("id") == id.databaseText).fetchOne(db) else { return }
            item.deletedAt = now
            item.updatedAt = now
            item.version += 1
            try item.update(db)
            let payments = RecurringPaymentRecord.filter(Column("deleted_at") == nil && Column("item_id") == id.databaseText)
            for row in try payments.fetchAll(db) { try Self.remove(row, now: now, db) }
        }
    }

    // MARK: - Settling a due day

    /// Entries that may already be this payment, the likeliest first. Looks further than `settle` does: a bill may be
    /// paid weeks late, or well ahead.
    public func candidates(for item: RecurringItemRecord, due: CalendarDay, now: Date = Date()) async throws -> [RecurringCandidate] {
        let early = item.unit == .week ? 7 * item.every : 31
        guard let from = due.adding(days: -early)?.date(in: timeZone), from < now else { return [] }
        return try await database.writer.read { db in
            var found: [(candidate: RecurringCandidate, likeness: Int)] = []
            for entry in try Self.expenses(item.currency, from: from, to: now, db) {
                let likeness = (RecurringMatch.isAlike(item.name, entry) ? 1 : 0) + (entry.amountMinor == item.amountMinor ? 1 : 0)
                guard likeness > 0 else { continue }
                var paidDay: CalendarDay?
                if let used = try Self.payment(paidWith: entry.id, db) {
                    // Late rent may have been taken for the next month's.
                    guard used.itemId == item.id, let day = CalendarDay(used.dueDay), day > due else { continue }
                    paidDay = day
                }
                found.append((RecurringCandidate(entry: entry, paidDay: paidDay), likeness))
            }
            found.sort { ($0.likeness, $0.candidate.entry.occurredAt) > ($1.likeness, $1.candidate.entry.occurredAt) }
            return found.prefix(5).map(\.candidate)
        }
    }

    /// Marks the day paid with an entry the app already has. An entry that paid a later day of the same item moves here.
    /// False when the entry is gone or pays for something else, or the day is already paid.
    public func pay(_ id: UUID, due: CalendarDay, with entryId: UUID, now: Date = Date()) async throws -> Bool {
        try await database.writer.write { db in
            guard try !Self.isPaid(id, due: due, db), let entry = try Self.liveEntry(entryId, db) else { return false }
            if let used = try Self.payment(paidWith: entry.id, db) {
                guard used.itemId == id, let day = CalendarDay(used.dueDay), day > due else { return false }
                try Self.remove(used, now: now, db)
            }
            try Self.set(.paid, item: id, due: due, entry: entry.id, now: now, db)
            return true
        }
    }

    /// Marks the day paid and logs the entry, both or neither. False when the day is already paid: a bank report may
    /// have settled it while the form was open.
    public func pay(_ id: UUID, due: CalendarDay, logging entry: TransactionRecord, now: Date = Date()) async throws -> Bool {
        try await database.writer.write { db in
            guard try !Self.isPaid(id, due: due, db) else { return false }
            try entry.insert(db)
            try Self.set(.paid, item: id, due: due, entry: entry.id, now: now, db)
            return true
        }
    }

    public func skip(_ id: UUID, due: CalendarDay, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard try !Self.isPaid(id, due: due, db) else { return }
            try Self.set(.skipped, item: id, due: due, entry: nil, now: now, db)
        }
    }

    /// Opens the day again. The entry that paid it stays, and the app does not pick that one for this day again.
    public func reopen(_ id: UUID, due: CalendarDay, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard let row = try Self.row(id, due: due, db) else { return }
            if row.state == .paid {
                try Self.set(.unmatched, item: id, due: due, entry: row.transactionId, now: now, db)
            } else {
                try Self.remove(row, now: now, db)
            }
        }
    }

    /// Finds the entries that paid for open days. Safe to call at any time and as often as needed.
    public func settle(now: Date = Date()) async throws {
        try await database.writer.write { db in
            try Self.followEntries(now: now, db)
            let refused = Dictionary(uniqueKeysWithValues: try RecurringPaymentRecord
                .filter(Column("deleted_at") == nil && Column("state") == "unmatched")
                .fetchAll(db).map { ("\($0.itemId) \($0.dueDay)", $0.transactionId) })
            var matches: [UUID: [(item: UUID, due: CalendarDay, distance: Int)]] = [:]
            for status in try statuses(now: now, db) {
                for due in status.overdue + [status.next].compactMap({ $0 }) {
                    let refusedEntry = refused["\(status.id) \(due)"] ?? nil
                    for entry in try entriesToMatch(status.item, due: due, db)
                    where entry.id != refusedEntry && RecurringMatch.isAlike(status.item.name, entry) {
                        let distance = abs(CalendarDay(entry.occurredAt, in: timeZone).days(since: due))
                        matches[entry.id, default: []].append((status.id, due, distance))
                    }
                }
            }
            // An entry that fits two items is left for the user.
            let clear = matches.compactMap { entry, fits in fits.count == 1 ? (entry: entry, fit: fits[0]) : nil }
                .sorted { ($0.fit.distance, $0.entry.uuidString) < ($1.fit.distance, $1.entry.uuidString) }
            var taken: Set<String> = []
            for (entry, fit) in clear where taken.insert("\(fit.item) \(fit.due)").inserted {
                try Self.set(.paid, item: fit.item, due: fit.due, entry: entry, now: now, db)
            }
        }
    }

    /// Expenses of the same amount inside the day's window that pay for nothing yet.
    private func entriesToMatch(_ item: RecurringItemRecord, due: CalendarDay, _ db: Database) throws -> [TransactionRecord] {
        guard let schedule = RecurringSchedule(item), let window = schedule.window(schedule.firstIndex(from: due)),
              let from = window.lowerBound.date(in: timeZone), let to = window.upperBound.date(in: timeZone) else { return [] }
        return try Self.expenses(item.currency, from: from, to: to, amountMinor: item.amountMinor, db)
            .filter { try Self.payment(paidWith: $0.id, db) == nil }
    }

    private static func expenses(_ currency: String, from: Date, to: Date, amountMinor: Int64? = nil,
                                 _ db: Database) throws -> [TransactionRecord] {
        try TransactionRecord.fetchAll(db, sql: """
            SELECT * FROM transactions
            WHERE kind = 'expense' AND deleted_at IS NULL AND merged_into_id IS NULL
              AND currency = ? AND occurred_at >= ? AND occurred_at < ? AND amount_minor = ifnull(?, amount_minor)
            """, arguments: [currency, from, to, amountMinor])
    }

    /// A paid day keeps up with its entry: joined to another report, or deleted by the user.
    private static func followEntries(now: Date, _ db: Database) throws {
        let changed = try RecurringPaymentRecord.fetchAll(db, sql: """
            SELECT p.* FROM recurring_payments p JOIN transactions t ON t.id = p.transaction_id
            WHERE p.deleted_at IS NULL AND p.state = 'paid' AND (t.deleted_at IS NOT NULL OR t.merged_into_id IS NOT NULL)
            """)
        for var row in changed {
            let entry = try row.transactionId.flatMap { try liveEntry($0, db) }
            if let entry, try payment(paidWith: entry.id, db) == nil {
                row.transactionId = entry.id
                row.updatedAt = now
                row.version += 1
                try row.update(db)
            } else {
                try remove(row, now: now, db)
            }
        }
    }

    /// The entry, or the one it was merged into. Nil when deleted.
    private static func liveEntry(_ id: UUID, _ db: Database) throws -> TransactionRecord? {
        guard let entry = try TransactionRecord.filter(Column("id") == id.databaseText).fetchOne(db),
              entry.deletedAt == nil else { return nil }
        return try entry.mergedIntoId.map { try liveEntry($0, db) } ?? entry
    }

    private static func payment(paidWith entry: UUID, _ db: Database) throws -> RecurringPaymentRecord? {
        try RecurringPaymentRecord
            .filter(Column("deleted_at") == nil && Column("state") == "paid" && Column("transaction_id") == entry.databaseText)
            .fetchOne(db)
    }

    private static func row(_ item: UUID, due: CalendarDay, _ db: Database) throws -> RecurringPaymentRecord? {
        try RecurringPaymentRecord
            .filter(Column("deleted_at") == nil && Column("item_id") == item.databaseText && Column("due_day") == due.description)
            .fetchOne(db)
    }

    private static func isPaid(_ item: UUID, due: CalendarDay, _ db: Database) throws -> Bool {
        guard let row = try row(item, due: due, db), row.state == .paid, let entry = row.transactionId else { return false }
        return try liveEntry(entry, db) != nil
    }

    private static func remove(_ row: RecurringPaymentRecord, now: Date, _ db: Database) throws {
        var row = row
        row.deletedAt = now
        row.updatedAt = now
        row.version += 1
        try row.update(db)
    }

    private static func set(_ state: RecurringPaymentRecord.State, item: UUID, due: CalendarDay, entry: UUID?,
                            now: Date, _ db: Database) throws {
        guard var row = try row(item, due: due, db) else {
            try RecurringPaymentRecord(itemId: item, dueDay: due.description, state: state, transactionId: entry, now: now).insert(db)
            return
        }
        row.state = state
        row.transactionId = entry
        row.updatedAt = now
        row.version += 1
        try row.update(db)
    }

    // MARK: - A report of something already marked paid

    /// The entry the user wrote, or logged from a picture, for a bill that this new report is about: same amount, a few days apart.
    /// `isAlike` when the report also names the item and nothing says it was paid another way.
    static func paidByHand(_ report: TransactionRecord, _ db: Database) throws -> (entry: TransactionRecord, isAlike: Bool)? {
        let rows = try Row.fetchAll(db, sql: """
            SELECT t.*, i.name AS item_name FROM transactions t
            JOIN recurring_payments p ON p.transaction_id = t.id AND p.deleted_at IS NULL AND p.state = 'paid'
            JOIN recurring_items i ON i.id = p.item_id
            WHERE t.source IN ('manual', 'text', 'voice', 'receipt', 'screenshot') AND t.kind = ?
              AND t.deleted_at IS NULL AND t.merged_into_id IS NULL AND t.amount_minor = ? AND t.currency = ?
              AND t.occurred_at BETWEEN ? AND ?
            ORDER BY t.occurred_at DESC
            """, arguments: [report.kind.rawValue, report.amountMinor, report.currency,
                             report.occurredAt.addingTimeInterval(-reportWindow), report.occurredAt.addingTimeInterval(reportWindow)])
        var possible: TransactionRecord?
        for row in rows {
            let entry = try TransactionRecord(row: row)
            // This bank has already reported that payment, so this is another one.
            let reports = try TransactionRecord.filter(Column("merged_into_id") == entry.id.databaseText).fetchAll(db)
            guard !reports.contains(where: { DuplicateRule.channel($0) == DuplicateRule.channel(report) }) else { continue }
            if RecurringMatch.isAlike(row["item_name"], report), try canBePaidTheSameWay(entry, report, db) { return (entry, true) }
            possible = possible ?? entry
        }
        return possible.map { ($0, false) }
    }

    /// Paid in cash, or from another wallet than the report's: may be two payments.
    private static func canBePaidTheSameWay(_ entry: TransactionRecord, _ report: TransactionRecord, _ db: Database) throws -> Bool {
        guard let id = entry.paymentMethodId,
              let wallet = try PaymentMethodRecord.filter(Column("id") == id.databaseText).fetchOne(db) else { return true }
        if wallet.kind == .cash { return false }
        if let other = report.paymentMethodId, other != id { return false }
        if let known = wallet.last4, let reported = report.cardLast4, known != reported { return false }
        return true
    }
}

enum RecurringMatch {
    /// Every word of the item's name that says something is in the entry's shop or note.
    static func isAlike(_ name: String, _ entry: TransactionRecord) -> Bool {
        let wanted = words(name).filter { !generic.contains($0) && $0.contains(where: \.isLetter) }
        guard !wanted.isEmpty else { return false }
        return wanted.isSubset(of: words([entry.merchant, entry.note].compactMap { $0 }.joined(separator: " ")))
    }

    /// Words of a payment, not of what it is for: "tiền", "trả", "thanh toán", "tháng", "phí", "chuyển khoản"…
    private static let generic: Set<String> = [
        "tien", "tra", "thanh", "toan", "thang", "phi", "chuyen", "khoan", "dong", "cuoc", "goi", "hang", "moi",
        "pay", "payment", "bill", "monthly", "fee", "the", "for",
    ]

    private static func words(_ text: String) -> Set<String> {
        Set(DuplicateRule.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}
