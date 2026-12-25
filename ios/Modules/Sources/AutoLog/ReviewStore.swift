import BankNotifications
import Core
import Foundation
import GRDB
import Persistence

/// What waits for the user, and their answers.
public struct ReviewStore: Sendable {
    public let database: AppDatabase

    public init(database: AppDatabase) { self.database = database }

    /// Notifications the app could not read, newest first.
    public func observeUnclear() -> AsyncValueObservation<[InboxRecord]> {
        ValueObservation.tracking { db in try Self.inbox(.unclear, db) }.values(in: database.writer)
    }

    public func unclear() async throws -> [InboxRecord] {
        try await database.writer.read { db in try Self.inbox(.unclear, db) }
    }

    /// Left out as an ad, a notice and so on, for the 30 days the text is kept.
    public func ignored() async throws -> [InboxRecord] {
        try await database.writer.read { db in try Self.inbox(.ignored, db) }
    }

    private static func inbox(_ state: InboxRecord.State, _ db: Database) throws -> [InboxRecord] {
        try InboxRecord.filter(Column("state") == state.rawValue).order(Column("received_at").desc).limit(200).fetchAll(db)
    }

    /// The user says what an unclear or left-out notification means.
    public func resolve(_ id: UUID, as reading: NotificationReading) async throws {
        try await database.writer.write { db in
            guard var row = try InboxRecord.filter(Column("id") == id.databaseText).fetchOne(db),
                  row.state == .unclear || row.state == .ignored else { return }
            if case .ignored = reading {
                row.state = .ignored
                row.reason = "byUser"
            } else {
                row.reason = nil
                try AutoLogger.save(NotificationReadResult(reading), for: &row, byUser: true, db)
            }
            try row.update(db)
        }
    }

    /// When the last notification arrived, so the setup screen can show that the shortcut works.
    public func lastReceived() async throws -> Date? {
        try await database.writer.read { db in
            try InboxRecord.filter(Column("app") != AutoLogger.applePayApp).order(Column("received_at").desc).fetchOne(db)?.receivedAt
        }
    }

    public func transaction(_ id: UUID) async throws -> TransactionRecord? {
        try await database.writer.read { db in try Self.transaction(id, db) }
    }

    /// Other reports joined to this transaction.
    public func merged(into id: UUID) async throws -> [TransactionRecord] {
        try await database.writer.read { db in
            try TransactionRecord.filter(Column("merged_into_id") == id.databaseText && Column("deleted_at") == nil).fetchAll(db)
        }
    }

    /// Undoes a merge: the report becomes its own transaction and gives back what it filled in.
    public func split(_ id: UUID, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard var extra = try Self.transaction(id, db), let mainId = extra.mergedIntoId else { return }
            if var main = try Self.transaction(mainId, db) {
                let filled = Set((extra.mergeFilled ?? "").split(separator: ",").map(String.init))
                // Only take back a value the user has not changed since.
                if filled.contains("merchant"), main.merchant == extra.merchant {
                    main.merchant = MergeUndo.oldMerchant(in: filled)
                    if main.source == .applepay { main.needsReview = true }
                }
                if filled.contains(MergeUndo.needsReview) { main.needsReview = true }
                if filled.contains("note"), main.note == extra.note { main.note = nil }
                if filled.contains("payment_method_id"), main.paymentMethodId == extra.paymentMethodId { main.paymentMethodId = nil }
                if filled.contains("card_last4"), main.cardLast4 == extra.cardLast4 { main.cardLast4 = nil }
                if filled.contains("category_id"), main.categoryId == extra.categoryId { main.categoryId = nil }
                main.updatedAt = now
                main.version += 1
                try main.update(db)
            }
            extra.mergedIntoId = nil
            extra.mergeFilled = nil
            // The shop may have been given a category while this report was hidden.
            if extra.categoryId == nil { extra.categoryId = try MerchantRules.category(for: extra.merchant, kind: extra.kind, db) }
            extra.updatedAt = now
            extra.version += 1
            try extra.update(db)
        }
    }

    /// Answers "possible duplicate": joins the two, or keeps both and drops the mark.
    public func settleDuplicate(_ id: UUID, isSame: Bool, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard var extra = try Self.transaction(id, db), let mainId = extra.possibleDuplicateOfId else { return }
            extra.updatedAt = now
            extra.version += 1
            // The other row may have been merged itself in the meantime: join the row it went into.
            var main = try Self.transaction(mainId, db)
            if let next = main?.mergedIntoId { main = try Self.transaction(next, db) }
            if isSame, let main, main.deletedAt == nil, main.id != extra.id {
                // One level only: reports merged into this row move along with it.
                let moveAlong = "UPDATE transactions SET merged_into_id = ?, version = version + 1, updated_at = ? WHERE merged_into_id = ?"
                try db.execute(sql: moveAlong, arguments: [main.id.databaseText, now, id.databaseText])
                try AutoLogger.merge(&extra, into: main, db)
            }
            extra.possibleDuplicateOfId = nil
            extra.needsReview = false
            try extra.update(db)
        }
    }

    /// The user looked at a transaction marked "check this" and it is right, or added the shop it lacked.
    public func confirm(_ id: UUID, merchant: String? = nil, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard var t = try Self.transaction(id, db) else { return }
            t.needsReview = false
            t.possibleDuplicateOfId = nil
            if let shop = merchant?.trimmingCharacters(in: .whitespacesAndNewlines), !shop.isEmpty { t.merchant = shop }
            t.updatedAt = now
            t.version += 1
            try t.update(db)
        }
    }

    private static func transaction(_ id: UUID, _ db: Database) throws -> TransactionRecord? {
        try TransactionRecord.filter(Column("id") == id.databaseText).fetchOne(db)
    }
}
