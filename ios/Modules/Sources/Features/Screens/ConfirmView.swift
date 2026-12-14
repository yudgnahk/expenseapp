import Persistence
import SwiftUI

/// Shows what the parser suggested so the user can fix it before saving.
/// Nothing from the server or the LLM is saved without this step.
struct ConfirmView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(model.pendingSuggestions, id: \.id) { t in
                TransactionRow(transaction: t, category: model.category(for: t.categoryId))
            }
            .navigationTitle(Text(l: "confirm.title"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            await model.confirm(model.pendingSuggestions)
                            dismiss()
                        }
                    } label: { Text(l: "common.save") }
                }
            }
        }
        // TODO(week 3): edit each field, low-confidence fields highlighted, send corrections to /v1/parse/feedback.
    }
}
