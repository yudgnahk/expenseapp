import Core
import Foundation
import GRDB

/// Editing saved entries, and the user's wallets.
extension TransactionStore {
    /// Saves what the user changed. `rememberCategory` also keeps the category for the same shop.
    /// Returns false when the entry is gone: deleted, or merged into another one, while the screen was open.
    @discardableResult
    public func edit(_ id: UUID, from original: TransactionDraft, to draft: TransactionDraft,
                     rememberCategory: Bool = false, now: Date = Date()) async throws -> Bool {
        try await database.writer.write { db in
            guard var t = try TransactionRecord
                .filter(Column("id") == id.databaseText && Column("deleted_at") == nil && Column("merged_into_id") == nil)
                .fetchOne(db) else { return false }
            draft.apply(to: &t, changedFrom: original)
            // The user has looked at it. "Is this the same purchase?" is another question and stays open.
            if t.possibleDuplicateOfId == nil { t.needsReview = false }
            t.updatedAt = now
            t.version += 1
            try t.update(db)
            if rememberCategory, let category = t.categoryId, let merchant = t.merchant {
                try MerchantRules.remember(category: category, for: merchant, kind: t.kind, now: now, db)
            }
            return true
        }
    }

    // MARK: - Wallets: cash, cards, bank accounts, e-wallets

    public func paymentMethods() async throws -> [PaymentMethodRecord] {
        try await database.writer.read { db in
            try PaymentMethodRecord.filter(Column("deleted_at") == nil).order(Column("created_at")).fetchAll(db)
        }
    }

    /// Adds a wallet, or updates the one with the same id.
    public func save(_ method: PaymentMethodRecord, now: Date = Date()) async throws {
        try await database.writer.write { db in
            var method = method
            method.updatedAt = now
            if let known = try PaymentMethodRecord.filter(Column("id") == method.id.databaseText).fetchOne(db) {
                method.version = known.version + 1
                try method.update(db)
            } else {
                try method.insert(db)
            }
        }
    }

    /// Entries keep pointing at a deleted wallet, so nothing in the history changes.
    public func deletePaymentMethod(_ id: UUID, now: Date = Date()) async throws {
        try await database.writer.write { db in
            guard var method = try PaymentMethodRecord.filter(Column("id") == id.databaseText).fetchOne(db) else { return }
            method.deletedAt = now
            method.updatedAt = now
            method.version += 1
            try method.update(db)
        }
    }
}
