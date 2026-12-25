import Persistence
import SwiftUI

/// Changes or deletes a saved entry. One the app logged by itself also shows where it came from.
struct EntryEditView: View {
    let model: AppModel
    let transaction: TransactionRecord
    /// The entry as it was when the screen opened. State, because `transaction` changes when a report is merged into it.
    @State private var original: TransactionDraft
    @State private var draft: TransactionDraft
    @State private var isTypingAmount = false
    @State private var remember = true
    @State private var confirmingDelete = false
    @State private var failed = false
    @State private var merged: [TransactionRecord] = []
    @State private var twin: TransactionRecord?
    @Environment(\.dismiss) private var dismiss

    init?(model: AppModel, transaction: TransactionRecord) {
        guard let draft = TransactionDraft(transaction) else { return nil }
        self.model = model
        self.transaction = transaction
        _original = State(initialValue: draft)
        _draft = State(initialValue: draft)
    }

    var body: some View {
        Form {
            if failed { Text(l: "edit.notSaved").foregroundStyle(.red) }
            // A question to answer comes first; otherwise the source is only background.
            if transaction.isAutoLogged, transaction.needsReview { review }
            EntryFields(model: model, draft: $draft, isTypingAmount: $isTypingAmount,
                        showsMerchant: transaction.isAutoLogged || transaction.merchant != nil, cardLast4: transaction.cardLast4)
            if canRemember {
                Section {
                    Toggle(isOn: $remember) { Text(String(format: L("edit.remember"), draft.merchant)) }
                } footer: {
                    Text(l: "edit.remember.footer")
                }
            }
            if transaction.isAutoLogged, !transaction.needsReview { review }
            Section {
                Button(role: .destructive) { confirmingDelete = true } label: { Text(l: "edit.delete") }
                    .confirmationDialog(Text(l: "edit.delete.question"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button(role: .destructive) {
                            Task {
                                await model.delete(transaction)
                                dismiss()
                            }
                        } label: { Text(l: "common.delete") }
                    }
            }
        }
        .task {
            merged = await model.mergedReports(of: transaction)
            twin = await model.possibleDuplicate(of: transaction)
        }
        .environment(\.timeZone, TimeZone(identifier: transaction.timeZone) ?? .current)
        .amountKeypad($draft.amount, isShown: isTypingAmount) { isTypingAmount = false }
        .navigationTitle(Text(l: "edit.title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // With unsaved changes, leaving is a choice: Cancel or Save.
        .navigationBarBackButtonHidden(hasChanges)
        .toolbar {
            if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { if await saveChanges() { dismiss() } }
                } label: { Text(l: "common.save") }
                    .disabled(!hasChanges || draft.amount.money == nil)
            }
        }
    }

    private var review: some View {
        ReviewSections(model: model, transaction: transaction, merged: merged, twin: twin,
                       canSave: draft.amount.money != nil, hasChanges: hasChanges) { await saveChanges() } done: { dismiss() }
    }

    private var hasChanges: Bool { draft.hasChanges(from: original) }

    /// Offered only when this edit gives the shop a category, so fixing a typo later does not change what is remembered.
    private var canRemember: Bool {
        draft.categoryId != nil && MerchantRules.pattern(for: draft.merchant) != nil
            && (draft.categoryId != original.categoryId || draft.merchant != original.merchant)
    }

    /// Returns false when there were changes and they could not be saved.
    private func saveChanges() async -> Bool {
        guard hasChanges else { return true }
        guard draft.amount.money != nil else { return false }
        failed = !(await model.edit(transaction, from: original, to: draft, rememberCategory: canRemember && remember))
        return !failed
    }
}

extension TransactionRecord {
    /// Logged from a notification or Apple Pay, not typed.
    var isAutoLogged: Bool { source == .notification || source == .applepay }
}
