import Persistence
import SwiftUI

/// A row that opens its details when the app logged it by itself.
struct TransactionLink: View {
    @Bindable var model: AppModel
    let transaction: TransactionRecord

    var body: some View {
        let row = TransactionRow(transaction: transaction, category: model.category(for: transaction.categoryId))
        if transaction.source == .notification || transaction.source == .applepay {
            NavigationLink { TransactionReviewView(model: model, transaction: transaction) } label: { row }
        } else {
            row
        }
    }
}

/// Where an auto-logged transaction came from, and the way to undo a merge.
struct TransactionReviewView: View {
    @Bindable var model: AppModel
    let transaction: TransactionRecord
    @Environment(\.dismiss) private var dismiss
    @State private var merged: [TransactionRecord] = []
    @State private var twin: TransactionRecord?

    var body: some View {
        List {
            Section { report(transaction) }
            if let twin {
                Section {
                    report(twin)
                    act("review.same") { await model.settleDuplicate(transaction, isSame: true) }
                    act("review.different") { await model.settleDuplicate(transaction, isSame: false) }
                } header: {
                    Text(l: "review.maybeDuplicate")
                }
            } else if transaction.needsReview {
                Section { act("review.correct") { await model.confirm(transaction) } }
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
        .navigationTitle(Text(l: "review.title"))
        .task {
            merged = await model.mergedReports(of: transaction)
            twin = await model.possibleDuplicate(of: transaction)
        }
    }

    private func act(_ key: LocalizedStringKey, _ work: @escaping () async -> Void) -> some View {
        Button {
            Task {
                await work()
                dismiss()
            }
        } label: { Text(l: key) }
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
        t.source == .applepay ? "Apple Pay" : t.sourceApp ?? L("review.typed")
    }
}
