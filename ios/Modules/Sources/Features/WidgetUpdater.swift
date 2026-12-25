import AppLock
import Core
import Foundation
import Persistence
import WidgetData
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Keeps the widgets in step with the database. An actor, so the last update always carries the newest entries.
public actor WidgetUpdater {
    public static let shared = WidgetUpdater()

    /// Watches the database for as long as the process lives, also when iOS started the app only to run a Shortcuts action.
    public nonisolated func start(_ store: TransactionStore) {
        Task { for try await _ in store.observeSnapshotChanges() { await update(from: store) } }
    }

    public func update(from store: TransactionStore) {
        let showsAmounts = WidgetAmounts().areShown(lockIsOn: AppLock.isOn())
        let currency = AppPreferences.primaryCurrency
        var snapshot = try? store.spendingSnapshot(currency: currency, showsAmounts: showsAmounts) {
            categoryName(key: $0.systemKey, custom: $0.name)
        }
        // Hiding must work even if the database can't be read.
        if snapshot == nil, !showsAmounts { snapshot = SpendingSnapshot(currency: currency, days: nil, categories: []) }
        guard let snapshot, SnapshotStore.standard().save(snapshot) else { return }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

/// Settings kept between launches, and needed where there is no `AppModel`.
public enum AppPreferences {
    private static let currencyKey = "settings.primaryCurrency", onboardingKey = "settings.hasCompletedOnboarding"

    public internal(set) static var primaryCurrency: Currency {
        get { UserDefaults.standard.string(forKey: currencyKey).flatMap(Currency.init(code:)) ?? .vnd }
        set { UserDefaults.standard.set(newValue.code, forKey: currencyKey) }
    }

    static var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: onboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: onboardingKey) }
    }
}

extension AppModel {
    var showsWidgetAmounts: Bool { WidgetAmounts().areShown(lockIsOn: lock.isOn) }

    func setWidgetAmounts(shown: Bool) {
        WidgetAmounts().setShown(shown, lockIsOn: lock.isOn)
        updateWidgets()
    }

    /// For what the database does not know: the currency, the lock, the language, a new day.
    func updateWidgets() {
        // Previews have no auto-logger, and their made-up entries must not reach the widgets.
        guard autoLogger != nil else { return }
        Task { await WidgetUpdater.shared.update(from: store) }
    }
}
