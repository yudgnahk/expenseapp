import Persistence
import SwiftUI

/// A row that opens the entry to change it.
struct TransactionLink: View {
    @Bindable var model: AppModel
    let transaction: TransactionRecord

    var body: some View {
        let row = TransactionRow(transaction: transaction, category: model.category(for: transaction.categoryId))
        if let editor = EntryEditView(model: model, transaction: transaction) {
            NavigationLink { editor } label: { row }
        } else {
            row
        }
    }
}

/// Where an auto-logged entry came from, and the way to undo a merge. Part of the edit screen.
struct ReviewSections: View {
    let model: AppModel
    let transaction: TransactionRecord
    let merged: [TransactionRecord]
    /// The entry this one may be a second report of.
    let twin: TransactionRecord?
    /// False while the form has no amount: an action saves the form first.
    let canSave: Bool
    let hasChanges: Bool
    /// Saves what the user changed on the form; false stops the action.
    let saveFirst: () async -> Bool
    let done: () -> Void

    var body: some View {
        Section {
            report(transaction)
            if transaction.possibleDuplicateOfId == nil, transaction.needsReview {
                act("review.correct") { await model.confirm(transaction) }
            }
        } header: {
            Text(l: "review.title")
        } footer: {
            if transaction.source == .applepay, transaction.needsReview, transaction.merchant == nil { Text(l: "review.noShop") }
        }
        if let twin {
            Section {
                report(twin)
                // Joining keeps the other entry's values, so unsaved changes here would be lost.
                act("review.same") { await model.settleDuplicate(transaction, isSame: true) }.disabled(hasChanges)
                act("review.different") { await model.settleDuplicate(transaction, isSame: false) }
            } header: {
                Text(l: "review.maybeDuplicate")
            }
        }
        if !merged.isEmpty {
            Section {
                ForEach(merged, id: \.id) { other in
                    report(other)
                    act("review.split") { await model.split(other) }
                }
            } header: {
                Text(l: "review.merged")
            }
        }
    }

    private func act(_ key: LocalizedStringKey, _ work: @escaping () async -> Void) -> some View {
        Button {
            Task {
                guard await saveFirst() else { return }
                await work()
                done()
            }
        } label: { Text(l: key) }
            .disabled(!canSave)
    }

    private func report(_ t: TransactionRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TransactionRow(transaction: t, category: model.category(for: t.categoryId))
            Text([source(of: t), t.cardLast4.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func source(of t: TransactionRecord) -> String {
        if t.source == .applepay { return "Apple Pay" }
        if t.source == .screenshot || t.source == .receipt { return L("review.fromImage") }
        guard let app = t.sourceApp else { return L("review.typed") }
        return app.isEmpty ? L("review.unknownApp") : app
    }
}
