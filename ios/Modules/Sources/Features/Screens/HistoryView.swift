import SwiftUI

struct HistoryView: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            ForEach(model.recent, id: \.id) { t in
                TransactionRow(transaction: t, category: model.category(for: t.categoryId))
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await model.delete(t) }
                        } label: {
                            Label { Text(l: "common.delete") } icon: { Image(systemName: "trash") }
                        }
                    }
            }
        }
        .overlay {
            if model.recent.isEmpty {
                ContentUnavailableView { Text(l: "history.empty") }
            }
        }
        .navigationTitle(Text(l: "history.title"))
        // TODO(week 5): search, filters, month sections, edit screen.
    }
}
