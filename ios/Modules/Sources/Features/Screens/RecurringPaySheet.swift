import AutoLog
import BankNotifications
import Core
import Persistence
import SwiftUI

/// "Paid": picks the entry that paid it when the app already has one, or logs a new one.
struct RecurringPaySheet: View {
    @Bindable var model: AppModel
    let item: RecurringItemRecord
    let due: CalendarDay
    @State private var draft: TransactionDraft
    @State private var candidates: [RecurringCandidate] = []
    @State private var isTypingAmount = false
    @State private var failed = false
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, item: RecurringItemRecord, due: CalendarDay) {
        self.model = model
        self.item = item
        self.due = due
        var draft = TransactionDraft(currency: model.primaryCurrency, paymentMethodId: item.paymentMethodId)
        if let money = item.money { draft.amount = AmountInput(money) }
        draft.categoryId = item.categoryId
        draft.note = item.name
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed { Text(l: "common.notSaved").foregroundStyle(.red) }
                if !candidates.isEmpty {
                    Section {
                        ForEach(candidates) { candidate in
                            Button { finish { await model.pay(item, due: due, with: candidate.id) } } label: {
                                VStack(alignment: .leading) {
                                    TransactionRow(transaction: candidate.entry, category: model.category(for: candidate.entry.categoryId))
                                    if let day = candidate.paidDay {
                                        Text(verbatim: String(format: L("recurring.pick.paidDay"),
                                                              day.displayDate.formatted(.dateTime.day().month())))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(isSaving)
                        }
                    } header: {
                        Text(l: "recurring.pick")
                    } footer: {
                        Text(l: "recurring.pick.footer")
                    }
                }
                EntryFields(model: model, draft: $draft, isTypingAmount: $isTypingAmount, canChangeKind: false)
            }
            .task(id: model.recent) { candidates = await model.candidates(for: item, due: due) }
            // The bank's report may arrive and pay it while this is open.
            .onChange(of: model.recurring) { if !isSaving, !model.isOpen(item, due: due) { dismiss() } }
            .amountKeypad($draft.amount, isShown: isTypingAmount) { isTypingAmount = false }
            .navigationTitle(Text(verbatim: item.name))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { finish { await model.pay(item, due: due, logging: draft) } } label: {
                        Text(l: candidates.isEmpty ? "common.save" : "recurring.logNew")
                    }
                    .disabled(draft.amount.money == nil || isSaving)
                }
            }
        }
    }

    private func finish(_ work: @escaping () async -> Bool) {
        isSaving = true
        Task {
            failed = !(await work())
            if failed, model.isOpen(item, due: due) { isSaving = false } else { dismiss() }
        }
    }
}
