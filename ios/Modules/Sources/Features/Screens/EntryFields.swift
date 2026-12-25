import Core
import Persistence
import SwiftUI

/// The fields of one entry, as sections of a `Form`. Pair it with `amountKeypad` on that form.
struct EntryFields: View {
    @Bindable var model: AppModel
    @Binding var draft: TransactionDraft
    @Binding var isTypingAmount: Bool
    /// The shop, for entries that can have one. Typed entries use the note.
    var showsMerchant = false
    /// Off where only an expense makes sense.
    var canChangeKind = true
    /// Suggested for a new wallet, so later payments with this card find it.
    var cardLast4: String?

    private enum Field { case merchant, note }
    @FocusState private var focus: Field?
    @State private var addingWallet = false

    var body: some View {
        Section {
            if canChangeKind {
                Picker(selection: Binding(get: { draft.kind }, set: { draft.setKind($0) })) {
                    Text(l: "entry.expense").tag(TransactionKind.expense)
                    Text(l: "entry.income").tag(TransactionKind.income)
                    if draft.kind == .transfer { Text(l: "entry.transfer").tag(TransactionKind.transfer) }
                } label: {
                    Text(l: "entry.kind")
                }
                .pickerStyle(.segmented)
            }
            AmountRow(amount: $draft.amount) {
                focus = nil
                isTypingAmount = true
            }
        }
        let categories = model.categories.filter { $0.kind == draft.kind }
        if !categories.isEmpty {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 4)], spacing: 8) {
                    ForEach(categories, id: \.id) { CategoryButton(category: $0, selection: $draft.categoryId) }
                }
                .padding(.vertical, 4)
            } header: {
                Text(l: "entry.category")
            }
        }
        Section {
            if showsMerchant {
                TextField(text: $draft.merchant) { Text(l: "entry.merchant") }.focused($focus, equals: .merchant)
            }
            TextField(text: $draft.note, axis: .vertical) { Text(l: "entry.note") }.focused($focus, equals: .note)
                .onChange(of: focus) { _, field in
                    if field != nil { isTypingAmount = false }
                }
            walletRow
                .sheet(isPresented: $addingWallet) {
                    WalletEditor(model: model, last4: cardLast4) { draft.paymentMethodId = $0.id }
                }
            DatePicker(selection: $draft.occurredAt) { Text(l: "entry.date") }
        }
    }

    private var walletRow: some View {
        LabeledContent {
            Menu {
                Picker(selection: $draft.paymentMethodId) {
                    Text(l: "wallet.none").tag(UUID?.none)
                    ForEach(model.paymentMethods, id: \.id) { method in
                        Label { Text(verbatim: method.title) } icon: { Image(systemName: method.kind.icon) }.tag(Optional(method.id))
                    }
                } label: {
                    Text(l: "entry.wallet")
                }
                .pickerStyle(.inline)
                Button { addingWallet = true } label: {
                    Label { Text(l: "wallet.add") } icon: { Image(systemName: "plus") }
                }
            } label: {
                if let method = model.paymentMethods.first(where: { $0.id == draft.paymentMethodId }) {
                    Text(verbatim: method.title)
                } else {
                    Text(l: draft.paymentMethodId == nil ? "wallet.choose" : "wallet.deleted")
                }
            }
        } label: {
            Text(l: "entry.wallet")
        }
    }
}

/// The amount, which opens the keypad, and its currency.
struct AmountRow: View {
    @Binding var amount: AmountInput
    /// Off where the currency of something saved can't change.
    var canChangeCurrency = true
    let onTap: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            Button(action: onTap) {
                Text(amount.text(locale: locale))
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(amount.money == nil ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(l: "entry.amount"))
            .accessibilityValue(Text(amount.money?.formatted() ?? "0"))
            if canChangeCurrency {
                Menu {
                    Picker(selection: Binding(get: { amount.currency }, set: { amount.setCurrency($0) })) {
                        ForEach(currencies, id: \.self) { Text(verbatim: $0.code).tag($0) }
                    } label: {
                        Text(l: "entry.currency")
                    }
                } label: {
                    Text(verbatim: amount.currency.code)
                }
                .accessibilityLabel(Text(l: "entry.currency"))
            } else {
                Text(verbatim: amount.currency.code).foregroundStyle(.secondary)
            }
        }
    }

    /// The choices in Settings, and the amount's own currency when it is another one.
    private var currencies: [Currency] {
        let known = ["VND", "USD", "NZD", "AUD", "EUR"].compactMap(Currency.init(code:))
        return known.contains(amount.currency) ? known : known + [amount.currency]
    }
}

private struct CategoryButton: View {
    let category: CategoryRecord
    @Binding var selection: UUID?

    var body: some View {
        let isSelected = selection == category.id
        let color = Color(hex: category.color) ?? .secondary
        Button { selection = isSelected ? nil : category.id } label: {
            VStack(spacing: 4) {
                Image(systemName: category.icon)
                    .foregroundStyle(isSelected ? .white : color)
                    .frame(width: 40, height: 40)
                    .background(isSelected ? color : color.opacity(0.15), in: .circle)
                Text(categoryName(key: category.systemKey, custom: category.name))
                    .font(.caption2)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(.rect)
        }
        // Plain, or a tap anywhere in the row would press every button in it.
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
