import Core
import Foundation

/// An entry while the user types or edits it.
public struct TransactionDraft: Hashable, Sendable {
    public private(set) var kind: TransactionKind = .expense
    public var amount: AmountInput
    public var categoryId: UUID?
    public var paymentMethodId: UUID?
    public var occurredAt: Date
    public var merchant = ""
    public var note = ""

    public init(currency: Currency, paymentMethodId: UUID? = nil, now: Date = Date()) {
        amount = AmountInput(currency: currency)
        self.paymentMethodId = paymentMethodId
        occurredAt = now
    }

    /// Nil when the entry's currency is one this version does not know: editing it would change the money.
    public init?(_ t: TransactionRecord) {
        guard let money = t.money else { return nil }
        kind = t.kind
        amount = AmountInput(money)
        categoryId = t.categoryId
        paymentMethodId = t.paymentMethodId
        occurredAt = t.occurredAt
        merchant = t.merchant ?? ""
        note = t.note ?? ""
    }

    /// Categories belong to one kind, so changing it clears the category.
    public mutating func setKind(_ new: TransactionKind) {
        guard new != kind else { return }
        kind = new
        categoryId = nil
    }

    /// Nil while there is no amount.
    public func newRecord(source: TransactionSource = .manual, timeZone: TimeZone = .current, now: Date = Date()) -> TransactionRecord? {
        amount.money.map {
            TransactionRecord(kind: kind, money: $0, occurredAt: occurredAt, timeZone: timeZone, categoryId: categoryId,
                              paymentMethodId: paymentMethodId, merchant: Self.clean(merchant),
                              note: Self.clean(note), source: source, now: now)
        }
    }

    public func hasChanges(from original: TransactionDraft) -> Bool {
        kind != original.kind || amount.money != original.amount.money || categoryId != original.categoryId
            || paymentMethodId != original.paymentMethodId || occurredAt != original.occurredAt
            || Self.clean(merchant) != Self.clean(original.merchant) || Self.clean(note) != Self.clean(original.note)
    }

    /// Writes only what the user changed: a bank notification may have filled in other fields while the screen was open.
    func apply(to t: inout TransactionRecord, changedFrom original: TransactionDraft) {
        if kind != original.kind {
            t.kind = kind
            t.categoryId = categoryId
        }
        if let money = amount.money, money != original.amount.money {
            t.amountMinor = money.minor
            t.currency = money.currency.code
        }
        if categoryId != original.categoryId { t.categoryId = categoryId }
        if paymentMethodId != original.paymentMethodId { t.paymentMethodId = paymentMethodId }
        if occurredAt != original.occurredAt { t.occurredAt = occurredAt }
        if Self.clean(merchant) != Self.clean(original.merchant) { t.merchant = Self.clean(merchant) }
        if Self.clean(note) != Self.clean(original.note) { t.note = Self.clean(note) }
    }

    private static func clean(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
