import APIClient
import AppLock
import AutoLog
import Core
import Foundation
import Observation
import OnDeviceParser
import Persistence

/// App-wide state for the SwiftUI views. Views read it; only it talks to the store and the API.
@MainActor
@Observable
public final class AppModel {
    public private(set) var recent: [TransactionRecord] = []
    public internal(set) var categories: [CategoryRecord] = []
    /// The user's wallets, cards and accounts.
    public internal(set) var paymentMethods: [PaymentMethodRecord] = []
    public private(set) var monthTotals: [String: Int64] = [:]
    public var primaryCurrency = AppPreferences.primaryCurrency {
        didSet {
            AppPreferences.primaryCurrency = primaryCurrency
            updateWidgets()
        }
    }
    public var hasCompletedOnboarding = AppPreferences.hasCompletedOnboarding {
        didSet { AppPreferences.hasCompletedOnboarding = hasCompletedOnboarding }
    }
    /// Suggestions waiting for the user to confirm, shown in ConfirmView.
    public var pendingSuggestions: [TransactionRecord] = []
    public var lastError: String?
    /// Card statements still to pay, the nearest due date first.
    public internal(set) var openStatements: [OpenStatement] = []
    /// Notifications the app could not read.
    public internal(set) var unclearNotifications: [InboxRecord] = []

    /// How every budget stands this month.
    public internal(set) var budgets = BudgetReport.empty
    /// Costs that come back, the nearest due day first.
    public internal(set) var recurring: [RecurringStatus] = []

    /// Nil in previews: no auto-logging and no reminders.
    @ObservationIgnored let autoLogger: AutoLogger?
    @ObservationIgnored let shortcutLinks: ShortcutLinks
    @ObservationIgnored let lock: AppLock
    @ObservationIgnored var autoLogObservations: [Task<Void, Never>] = []
    @ObservationIgnored var budgetData = BudgetData()
    @ObservationIgnored var budgetObservations: [Task<Void, Never>] = []
    @ObservationIgnored var recurringObservations: [Task<Void, Never>] = []
    @ObservationIgnored let store: TransactionStore
    @ObservationIgnored let api: APIClient?
    @ObservationIgnored private var observation: Task<Void, Never>?

    public init(store: TransactionStore, api: APIClient?, autoLogger: AutoLogger? = nil, shortcutLinks: ShortcutLinks = ShortcutLinks(),
                lock: AppLock = .standard()) {
        self.store = store
        self.api = api
        self.autoLogger = autoLogger
        self.shortcutLinks = shortcutLinks
        self.lock = lock
    }

    /// Starts live updates of the recent list. Call once from the root view's `.task`.
    public func start() async {
        do {
            categories = try await store.categories()
            paymentMethods = try await store.paymentMethods()
            // Now, not with the first live update: a form opened from a widget starts with the last wallet used.
            recent = try await store.recent()
        } catch {
            lastError = error.localizedDescription
        }
        observation?.cancel()
        observation = Task { [weak self, store] in
            do {
                for try await list in store.observeRecent() {
                    guard let self else { return }
                    await self.apply(recent: list)
                }
            } catch {
                self?.lastError = error.localizedDescription
            }
        }
        observeAutoLog()
        observeBudgets()
        observeRecurring()
    }

    private func apply(recent list: [TransactionRecord]) async {
        recent = list
        let cal = Calendar.current
        let start = cal.dateInterval(of: .month, for: Date())?.start ?? Date()
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? Date()
        monthTotals = (try? await store.expenseTotals(from: start, to: end)) ?? [:]
    }

    public enum QuickAddResult: Equatable {
        /// Parsed on device and saved.
        case saved(count: Int)
        /// Needs the server (week 3) or the user's input.
        case needsReview
    }

    /// The quick input on Overview: "cà phê 35k" is saved at once, on device.
    /// Anything the rules can't read goes to review instead (the server parse arrives in week 3).
    public func quickAdd(_ text: String) async -> QuickAddResult {
        guard let items = QuickTextParser.parse(text, defaultCurrency: primaryCurrency) else {
            return .needsReview
        }
        let records = items.map {
            TransactionRecord(money: $0.money, note: $0.description, source: .text)
        }
        do {
            try await store.add(records)
            return .saved(count: records.count)
        } catch {
            lastError = error.localizedDescription
            return .needsReview
        }
    }

    public func confirm(_ suggestions: [TransactionRecord]) async {
        do {
            try await store.add(suggestions)
            pendingSuggestions = []
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func delete(_ transaction: TransactionRecord) async {
        do {
            try await store.softDelete(id: transaction.id)
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func category(for id: UUID?) -> CategoryRecord? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }
}

extension AppModel {
    /// A model on an in-memory database with no server, for previews and tests.
    public static func preview() -> AppModel {
        let db = try! AppDatabase.inMemory()
        return AppModel(store: TransactionStore(database: db), api: nil)
    }
}
