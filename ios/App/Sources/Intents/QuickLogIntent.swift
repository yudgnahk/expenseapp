import AppIntents
import Core
import Foundation
import OnDeviceParser
import Persistence

/// "Hey Siri, log spending in ExpenseApp": logs "cà phê 35k" without opening the app.
/// Uses the on-device parser only; anything it can't read asks the user to open the app.
struct QuickLogIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.quickLog.title"

    @Parameter(title: "intent.quickLog.text")
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // TODO(week 6): read the primary currency from settings.
        guard let items = QuickTextParser.parse(text, defaultCurrency: .vnd) else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "intent.quickLog.openApp")))
        }
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        let records = items.map { TransactionRecord(money: $0.money, note: $0.description, source: .text) }
        try await TransactionStore(database: database).add(records)
        let message = String(format: String(localized: "intent.quickLog.saved"), records.count)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

struct ExpenseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuickLogIntent(),
            // Vietnamese phrases go in an AppShortcuts.xcstrings catalog (week 6).
            phrases: ["Log spending in \(.applicationName)"],
            shortTitle: "intent.quickLog.title",
            systemImageName: "plus.circle"
        )
    }
}
