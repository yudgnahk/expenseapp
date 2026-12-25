import Core
import Foundation
import Persistence

/// Typing and editing entries, and the user's wallets.
extension AppModel {
    /// An empty entry for the keypad, in the main currency, paid the way the last typed entry was.
    func newDraft() -> TransactionDraft {
        let last = recent.filter { $0.source == .manual }.max { $0.createdAt < $1.createdAt }?.paymentMethodId
        return TransactionDraft(currency: primaryCurrency, paymentMethodId: paymentMethods.first { $0.id == last }?.id)
    }

    /// Returns false when nothing was saved.
    func add(_ draft: TransactionDraft) async -> Bool {
        guard let record = draft.newRecord() else { return false }
        return await saved { try await store.add([record]); return true }
    }

    /// Returns false when nothing was saved.
    func edit(_ t: TransactionRecord, from original: TransactionDraft, to draft: TransactionDraft, rememberCategory: Bool) async -> Bool {
        await saved { try await store.edit(t.id, from: original, to: draft, rememberCategory: rememberCategory) }
    }

    func save(_ method: PaymentMethodRecord) async -> Bool {
        await saved {
            try await store.save(method)
            paymentMethods = try await store.paymentMethods()
            return true
        }
    }

    func delete(_ method: PaymentMethodRecord) async {
        _ = await saved {
            try await store.deletePaymentMethod(method.id)
            paymentMethods = try await store.paymentMethods()
            return true
        }
    }

    /// Runs the work and reports an error. False when nothing was saved.
    func saved(_ work: () async throws -> Bool) async -> Bool {
        do {
            return try await work()
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }
}
