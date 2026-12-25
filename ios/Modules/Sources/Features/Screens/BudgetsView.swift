import Core
import Foundation
import Persistence
import SwiftUI

/// Every budget this month, and what no budget counts.
struct BudgetsView: View {
    @Bindable var model: AppModel
    @State private var editing: BudgetStatus?
    @State private var adding = false

    var body: some View {
        List {
            let report = model.budgets
            Section {
                ForEach(report.budgets) { budget in
                    Button { editing = budget } label: { BudgetRow(model: model, budget: budget) }
                        .buttonStyle(.plain)
                }
            } footer: {
                if !report.budgets.isEmpty, !report.otherCurrencies.isEmpty {
                    Text(String(format: L("reports.notIncluded"), model.amountsText(report.otherCurrencies)))
                }
            }
            if !report.uncategorized.isEmpty {
                Section {
                    NavigationLink {
                        HistoryList(model: model, query: uncategorizedQuery).navigationTitle(Text(l: "history.uncategorized"))
                    } label: {
                        LabeledContent {
                            Text(model.amountsText(report.uncategorized)).monospacedDigit()
                        } label: {
                            Text(l: "history.uncategorized")
                        }
                    }
                } footer: {
                    Text(l: "budget.uncategorized.footer")
                }
            }
        }
        .overlay {
            if model.budgets.budgets.isEmpty {
                ContentUnavailableView {
                    Text(l: "budget.empty")
                } description: {
                    Text(l: "budget.empty.body")
                } actions: {
                    Button { adding = true } label: { Text(l: "budget.add") }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(Text(l: "budget.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label { Text(l: "budget.add") } icon: { Image(systemName: "plus") } }
            }
        }
        .sheet(isPresented: $adding) { BudgetEditor(model: model) }
        .sheet(item: $editing) { BudgetEditor(model: model, budget: $0) }
    }

    private var uncategorizedQuery: HistoryQuery {
        var query = HistoryQuery()
        query.kind = .expense
        query.category = .uncategorized
        query.interval = BudgetMonth(Date(), in: .current).interval(in: .current)
        return query
    }
}

/// One budget: what is left, and a bar for what is used.
struct BudgetRow: View {
    let model: AppModel
    let budget: BudgetStatus

    var body: some View {
        let category = model.category(for: budget.id.categoryId)
        let isOver = budget.left.minor < 0
        HStack(spacing: 12) {
            Image(systemName: category?.icon ?? "sum")
                .foregroundStyle(Color(hex: category?.color) ?? .accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: model.title(of: budget.id))
                    Spacer()
                    Text(verbatim: String(format: L(isOver ? "budget.over" : "budget.left"), left))
                        .monospacedDigit()
                        .foregroundStyle(isOver ? .red : .primary)
                }
                ProgressView(value: min(budget.usedShare, 1))
                    .tint(isOver ? .red : budget.usedShare >= 0.8 ? .orange : .accentColor)
                Text(verbatim: detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var left: String { Money(minor: abs(budget.left.minor), currency: budget.left.currency).formatted() }

    private var detail: String {
        let used = String(format: L("budget.used"), budget.spent.formatted(), budget.available.formatted())
        guard budget.carried.minor > 0 else { return used }
        return used + "\n" + String(format: L("budget.carried"), budget.carried.formatted())
    }
}

/// On Overview: the budgets closest to their limit.
struct BudgetSection: View {
    @Bindable var model: AppModel

    var body: some View {
        Section {
            ForEach(model.budgets.budgets.prefix(3)) { BudgetRow(model: model, budget: $0) }
            NavigationLink { BudgetsView(model: model) } label: {
                Text(l: model.budgets.budgets.isEmpty ? "budget.set" : "budget.seeAll")
            }
        } header: {
            Text(l: "budget.header")
        }
    }
}

/// Sets, changes or removes one budget.
struct BudgetEditor: View {
    let model: AppModel
    private let budget: BudgetStatus?
    @State private var categoryId: UUID?
    @State private var amount: AmountInput
    @State private var rollsOver: Bool
    @State private var isTypingAmount: Bool
    @State private var askingToDelete = false
    @State private var failed = false
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, budget: BudgetStatus? = nil) {
        self.model = model
        self.budget = budget
        _categoryId = State(initialValue: budget?.id.categoryId)
        _amount = State(initialValue: budget.map { AmountInput($0.amount) } ?? AmountInput(currency: model.primaryCurrency))
        _rollsOver = State(initialValue: budget?.rollsOver ?? false)
        _isTypingAmount = State(initialValue: budget == nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed { Text(l: "common.notSaved").foregroundStyle(.red) }
                Section {
                    if let budget {
                        LabeledContent { Text(verbatim: model.title(of: budget.id)) } label: { Text(l: "budget.for") }
                    } else {
                        Picker(selection: $categoryId) {
                            Text(l: "budget.all").tag(UUID?.none)
                            ForEach(model.categories.filter { $0.kind == .expense }, id: \.id) { category in
                                Text(verbatim: categoryName(key: category.systemKey, custom: category.name)).tag(Optional(category.id))
                            }
                        } label: {
                            Text(l: "budget.for")
                        }
                    }
                    AmountRow(amount: $amount, canChangeCurrency: budget == nil) { isTypingAmount = true }
                } footer: {
                    Text(l: isTaken ? "budget.taken" : budget == nil ? "budget.amount.footer" : "budget.change.footer")
                        .foregroundStyle(isTaken ? .red : .secondary)
                }
                Section {
                    Toggle(isOn: $rollsOver) { Text(l: "budget.rollsOver") }
                } footer: {
                    Text(l: "budget.rollsOver.footer")
                }
                if budget != nil {
                    Section {
                        Button(role: .destructive) { askingToDelete = true } label: { Text(l: "budget.delete") }
                    }
                }
            }
            .amountKeypad($amount, isShown: isTypingAmount) { isTypingAmount = false }
            .navigationTitle(Text(l: budget == nil ? "budget.add" : "budget.edit"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { Text(l: "common.save") }.disabled(amount.money == nil || isTaken || isSaving)
                }
            }
            .confirmationDialog(Text(l: "budget.delete.question"), isPresented: $askingToDelete, titleVisibility: .visible) {
                Button(role: .destructive, action: delete) { Text(l: "common.delete") }
            } message: {
                Text(l: "budget.delete.body")
            }
        }
    }

    /// Saving a new one must not change a budget the user already has.
    private var isTaken: Bool {
        budget == nil && model.budgets.budgets.contains { $0.id == .init(categoryId: categoryId, currency: amount.currency.code) }
    }

    private func save() {
        guard let money = amount.money else { return }
        close { await model.setBudget(categoryId: categoryId, money: money, rollsOver: rollsOver) }
    }

    private func delete() {
        guard let id = budget?.id else { return }
        close { await model.deleteBudget(id) }
    }

    /// Closes the sheet when the work succeeds, and says so when it doesn't.
    private func close(after work: @escaping () async -> Bool) {
        isSaving = true
        Task {
            // Stays "saving" once saved: a second tap while the sheet closes must do nothing.
            failed = !(await work())
            if failed { isSaving = false } else { dismiss() }
        }
    }
}
