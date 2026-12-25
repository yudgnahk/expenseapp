import AppIntents
import AutoLog
import Core
import Features
import Foundation
import OnDeviceParser
import Persistence

/// "Hey Siri, log spending in ExpenseApp": Siri asks what was spent, hears "cà phê ba mươi lăm nghìn", and it is saved.
/// A phrase can't hold free text, so it always takes two turns. Reads on this phone only, and never guesses:
/// what is unclear is asked again.
struct QuickLogIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.quickLog.title"
    static let description = IntentDescription("intent.quickLog.description")
    /// Works on a locked phone: the answer only repeats what was just said.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "intent.quickLog.text", requestValueDialog: "intent.quickLog.ask")
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // TODO(week 6): read the primary currency from settings.
        guard let items = SpokenTextParser.parse(text, defaultCurrency: .vnd) else {
            throw $text.needsValueError("intent.quickLog.unclear")
        }
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        let store = TransactionStore(database: database)
        try await store.add(items.map { TransactionRecord($0) })
        // The entry may pay a recurring bill. Both before the end, because iOS may stop the app right after this action.
        try? await CardReminderScheduler.refresh(database: database)
        await WidgetUpdater.shared.update(from: store)
        let saved = items.map { item in
            let entry = "\(item.description) \(item.money.formatted())"
            guard item.daysAgo > 0, let day = Calendar.current.date(byAdding: .day, value: -item.daysAgo, to: Date()) else { return entry }
            return entry + " (\(day.formatted(.dateTime.day().month())))"
        }.formatted(.list(type: .and))
        return .result(dialog: "intent.quickLog.saved \(saved)")
    }
}

/// Opens the voice screen and starts listening. For Back Tap, Spotlight and the Shortcuts widget.
struct SpeakExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.speak.title"
    static let description = IntentDescription("intent.speak.description")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceRequest.shared.ask()
        return .result()
    }
}

struct ExpenseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // The Vietnamese phrases are in AppShortcuts.xcstrings, under the first phrase of each shortcut.
        AppShortcut(
            intent: QuickLogIntent(),
            phrases: [
                "Log spending in \(.applicationName)",
                "Log an expense in \(.applicationName)",
                "Add an expense to \(.applicationName)",
            ],
            shortTitle: "intent.quickLog.title",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: SpeakExpenseIntent(),
            phrases: ["Open voice logging in \(.applicationName)"],
            shortTitle: "intent.speak.title",
            systemImageName: "mic"
        )
    }
}
