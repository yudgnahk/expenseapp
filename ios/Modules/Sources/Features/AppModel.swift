import APIClient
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
    public private(set) var categories: [CategoryRecord] = []
    public private(set) var monthTotals: [String: Int64] = [:]
    public var primaryCurrency: Currency = .vnd
    public var hasCompletedOnboarding = false
    /// Suggestions waiting for the user to confirm, shown in ConfirmView.
    public var pendingSuggestions: [TransactionRecord] = []
    public var lastError: String?

    @ObservationIgnored let store: TransactionStore
    @ObservationIgnored let api: APIClient?
    @ObservationIgnored private var observation: Task<Void, Never>?

    public init(store: TransactionStore, api: APIClient?) {
        self.store = store
        self.api = api
    }

    /// Starts live updates of the recent list. Call once from the root view's `.task`.
    public func start() async {
        do {
            categories = try await store.categories()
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
