import AppIntents
import AutoLog
import Features
import Foundation
import ImageReading
import Persistence
import UniformTypeIdentifiers

/// Runs from a shortcut that takes a screenshot, started by Back Tap or the Action button.
/// Setup: docs/huong-dan-ghi-tu-anh.md.
///
/// One clear payment is logged at once. For anything else nothing is saved and the app opens on what was found.
/// The image is read on this iPhone and then dropped.
struct LogImageIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.logImage.title"
    static let description = IntentDescription("intent.logImage.description")
    /// The answer names an amount and a shop, so not on a locked phone.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    // An English key for the same reason as in `LogNotificationIntent`.
    static var parameterSummary: some ParameterSummary { Summary("Log payments in \(\.$image)") }

    @Parameter(title: "intent.logImage.field.image", supportedContentTypes: [.image],
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var image: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let answer = try await log()
        return .result(value: answer, dialog: IntentDialog(stringLiteral: answer))
    }

    private func log() async throws -> String {
        guard let reading = try? await TextScanner.read(image.data, defaultCurrency: AppPreferences.primaryCurrency) else {
            return String(localized: "intent.logImage.unreadable")
        }
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        switch try await ImageLogger(database: database).logIfClear(reading) {
        case .logged(let record):
            // The payment may settle a recurring bill. Both before the end, because iOS may stop the app right after.
            try? await CardReminderScheduler.refresh(database: database)
            await WidgetUpdater.shared.update(from: TransactionStore(database: database))
            let amount = record.money?.formatted() ?? ""
            guard let shop = record.merchant else { return String(format: String(localized: "intent.logImage.saved"), amount) }
            return String(format: String(localized: "intent.logImage.savedAt"), amount, shop)
        case .alreadyLogged:
            return String(localized: "intent.logImage.alreadyLogged")
        case .nothingFound:
            return String(localized: "intent.logImage.nothing")
        case .oneTimeCode:
            return String(localized: "intent.logImage.oneTimeCode")
        case .choose(let scan):
            await ScanInbox.shared.put(scan)
            return await openApp() ? String(localized: "intent.logImage.choose") : String(localized: "intent.logImage.openApp")
        }
    }

    /// False when iOS left the app closed: the user is then asked to open it, and finds the same list there.
    private func openApp() async -> Bool {
        guard #available(iOS 26.0, *), systemContext.currentMode.canContinueInForeground else { return false }
        do {
            try await continueInForeground(alwaysConfirm: false)
            return true
        } catch {
            return false
        }
    }
}
