import Core
import Persistence
import SwiftUI

/// The user's wallets, cards and accounts.
struct WalletsView: View {
    @Bindable var model: AppModel
    @State private var editing: PaymentMethodRecord?
    @State private var adding = false

    var body: some View {
        List {
            ForEach(model.paymentMethods, id: \.id) { method in
                Button { editing = method } label: {
                    Label { Text(verbatim: method.title) } icon: { Image(systemName: method.kind.icon) }
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button(role: .destructive) { Task { await model.delete(method) } } label: { Text(l: "common.delete") }
                }
            }
        }
        .overlay {
            if model.paymentMethods.isEmpty {
                ContentUnavailableView { Text(l: "wallet.empty") } description: { Text(l: "wallet.empty.body") }
            }
        }
        .navigationTitle(Text(l: "wallet.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label { Text(l: "wallet.add") } icon: { Image(systemName: "plus") } }
            }
        }
        .sheet(isPresented: $adding) { WalletEditor(model: model) }
        .sheet(item: $editing) { WalletEditor(model: model, method: $0) }
    }
}

/// Adds or changes one wallet.
struct WalletEditor: View {
    let model: AppModel
    private let method: PaymentMethodRecord?
    private let onSave: (PaymentMethodRecord) -> Void
    @State private var name: String
    @State private var kind: PaymentMethodKind
    @State private var last4: String
    @State private var failed = false
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, method: PaymentMethodRecord? = nil, last4: String? = nil,
         onSave: @escaping (PaymentMethodRecord) -> Void = { _ in }) {
        self.model = model
        self.method = method
        self.onSave = onSave
        _name = State(initialValue: method?.name ?? "")
        _kind = State(initialValue: method?.kind ?? (last4 == nil ? .cash : .card))
        _last4 = State(initialValue: method?.last4 ?? last4 ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed { Text(l: "common.notSaved").foregroundStyle(.red) }
                Picker(selection: $kind) {
                    ForEach(PaymentMethodKind.allCases, id: \.self) { Text(l: $0.nameKey).tag($0) }
                } label: {
                    Text(l: "wallet.kind")
                }
                // Left empty, the wallet takes the name of its kind: enough for "Cash".
                TextField(text: $name, prompt: Text(l: kind.nameKey)) { Text(l: "wallet.name") }
                if kind != .cash {
                    Section {
                        TextField(text: $last4) { Text(l: "wallet.last4") }
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    } footer: {
                        Text(l: isLast4Taken ? "wallet.last4.taken" : "wallet.last4.footer")
                    }
                }
            }
            .navigationTitle(Text(l: method == nil ? "wallet.add" : "wallet.edit"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { Text(l: "common.save") }.disabled(!isLast4Valid || isSaving)
                }
            }
        }
    }

    /// Never the full card number: only its last four digits.
    private var isLast4Valid: Bool {
        kind == .cash || last4.isEmpty || (last4.count == 4 && last4.allSatisfy { $0.isASCII && $0.isNumber })
    }

    /// Entries are matched to a card only when one wallet has its digits.
    private var isLast4Taken: Bool {
        !last4.isEmpty && model.paymentMethods.contains { $0.id != method?.id && $0.last4 == last4 }
    }

    private func save() {
        let now = Date()
        var saved = method ?? PaymentMethodRecord(name: "", kind: kind, currency: model.primaryCurrency.code, now: now)
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.name = typed.isEmpty ? kind.name : typed
        saved.kind = kind
        saved.last4 = kind == .cash || last4.isEmpty ? nil : last4
        isSaving = true
        Task { [saved] in
            failed = !(await model.save(saved))
            guard !failed else {
                isSaving = false
                return
            }
            onSave(saved)
            dismiss()
        }
    }
}

extension PaymentMethodRecord {
    var title: String { last4.map { "\(name) ••\($0)" } ?? name }
}

extension PaymentMethodKind {
    var icon: String {
        switch self {
        case .cash: "banknote"
        case .card: "creditcard"
        case .bank: "building.columns"
        case .ewallet: "iphone"
        }
    }

    var nameKey: LocalizedStringKey {
        switch self {
        case .cash: "wallet.kind.cash"
        case .card: "wallet.kind.card"
        case .bank: "wallet.kind.bank"
        case .ewallet: "wallet.kind.ewallet"
        }
    }

    var name: String { String(localized: String.LocalizationValue("wallet.kind." + rawValue), bundle: .module) }
}
