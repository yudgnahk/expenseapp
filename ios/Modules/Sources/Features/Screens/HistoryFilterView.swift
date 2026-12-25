import Persistence
import SwiftUI

/// The filters of the History screen. Choices apply at once to the list behind the sheet.
struct HistoryFilterView: View {
    @Bindable var model: AppModel
    @Binding var filter: HistoryFilter
    @Environment(\.dismiss) private var dismiss
    @State private var currencies: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                Section { period }
                Section {
                    kind
                    category
                    // Keep the picker while a currency is picked, so that it can be taken off again.
                    if currencies.count > 1 || filter.currency != nil { currency }
                }
                Section {
                    Toggle(isOn: $filter.needsReviewOnly) { Text(l: "history.needsReviewOnly") }
                }
                Section {
                    Button(role: .destructive) { filter.clearChoices() } label: { Text(l: "history.clearFilters") }
                        .disabled(!filter.hasChoices)
                }
            }
            .navigationTitle(Text(l: "history.filters"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(l: "common.done") }
                }
            }
            .task { currencies = await model.usedCurrencies() }
        }
    }

    @ViewBuilder private var period: some View {
        Picker(selection: $filter.period) {
            ForEach(HistoryPeriod.allCases) { Text(periodKey($0), bundle: .module).tag($0) }
        } label: {
            Text(l: "history.period")
        }
        if filter.period == .custom {
            DatePicker(selection: $filter.firstDay, displayedComponents: .date) { Text(l: "history.from") }
            DatePicker(selection: $filter.lastDay, displayedComponents: .date) { Text(l: "history.to") }
        }
    }

    private var kind: some View {
        Picker(selection: $filter.kind) {
            Text(l: "history.any").tag(TransactionKind?.none)
            Text(l: "history.kind.expense").tag(TransactionKind?.some(.expense))
            Text(l: "history.kind.income").tag(TransactionKind?.some(.income))
            Text(l: "history.kind.transfer").tag(TransactionKind?.some(.transfer))
        } label: {
            Text(l: "history.kind")
        }
    }

    private var category: some View {
        Picker(selection: $filter.category) {
            Text(l: "history.any").tag(HistoryQuery.CategoryChoice.any)
            Text(l: "history.uncategorized").tag(HistoryQuery.CategoryChoice.uncategorized)
            ForEach(model.categories, id: \.id) { c in
                Text(categoryName(key: c.systemKey, custom: c.name)).tag(HistoryQuery.CategoryChoice.only(c.id))
            }
        } label: {
            Text(l: "history.category")
        }
    }

    private var currency: some View {
        Picker(selection: $filter.currency) {
            Text(l: "history.any").tag(String?.none)
            ForEach(currencies, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
        } label: {
            Text(l: "history.currency")
        }
    }

    private func periodKey(_ period: HistoryPeriod) -> LocalizedStringKey {
        switch period {
        case .all: "history.any"
        case .thisMonth: "history.period.thisMonth"
        case .lastMonth: "history.period.lastMonth"
        case .last3Months: "history.period.last3Months"
        case .custom: "history.period.custom"
        }
    }
}
