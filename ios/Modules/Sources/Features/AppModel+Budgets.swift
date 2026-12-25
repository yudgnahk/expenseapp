import Core
import Foundation
import Persistence

extension AppModel {
    func observeBudgets() {
        budgetObservations.forEach { $0.cancel() }
        budgetObservations = [
            Task { [weak self, store] in
                do {
                    for try await data in store.observeBudgets() {
                        self?.budgetData = data
                        self?.refreshBudgets()
                    }
                } catch { self?.lastError = error.localizedDescription }
            },
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in () }) {
                    self?.refreshBudgets()
                }
            },
        ]
    }

    /// Also when the month may have changed with no new entry.
    func refreshBudgets() {
        budgets = BudgetReport(budgetData, month: BudgetMonth(Date(), in: .current), timeZone: .current)
    }

    /// False when it was not saved.
    func setBudget(categoryId: UUID?, money: Money, rollsOver: Bool) async -> Bool {
        do {
            try await store.setBudget(categoryId: categoryId, money: money, rollsOver: rollsOver)
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func deleteBudget(_ id: BudgetStatus.ID) async -> Bool {
        do {
            try await store.deleteBudget(id)
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// "Food", or "All spending" for the budget without a category.
    func title(of id: BudgetStatus.ID) -> String {
        guard let categoryId = id.categoryId else { return L("budget.all") }
        let category = category(for: categoryId)
        return categoryName(key: category?.systemKey, custom: category?.name)
    }
}
