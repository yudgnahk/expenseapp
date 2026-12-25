import SwiftUI

struct HistoryView: View {
    @Bindable var model: AppModel
    @State private var filter = HistoryFilter()
    @State private var showingFilters = false

    var body: some View {
        HistoryList(model: model, query: model.query(for: filter), showsTotals: filter.hasChoices || !filter.text.isEmpty)
            .searchable(text: $filter.text, prompt: Text(l: "history.searchPrompt"))
            .navigationTitle(Text(l: "history.title"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingFilters = true } label: {
                        Label { Text(l: filter.hasChoices ? "history.filtersOn" : "history.filters") } icon: {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .symbolVariant(filter.hasChoices ? .fill : .none)
                        }
                    }
                }
            }
            .sheet(isPresented: $showingFilters) { HistoryFilterView(model: model, filter: $filter) }
    }
}
