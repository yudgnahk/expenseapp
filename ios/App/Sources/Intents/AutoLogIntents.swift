import AppIntents
import AutoLog
import BankNotifications
import Features
import Foundation
import Persistence

// Shortcuts automations run these in the background, often on a locked phone. They return nothing:
// a result would be shown, or could start another automation. They update the widgets before they end, because iOS may
// stop the app right after. Setup: docs/huong-dan-tu-dong-ghi.md.

/// Runs from the "Notification" automation for the user's bank, wallet and shopping apps.
///
/// App Intents has no type for a notification (checked in the iOS 27 updates page), so Shortcuts turns the
/// Notification variable into text for the first box. Nobody documents what that text holds, so the four
/// separate boxes stay: when they are filled, they are used.
struct LogNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.logNotification.title"
    static let description = IntentDescription("intent.logNotification.description")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    // An English key, unlike the others: Shortcuts looks it up as "Log ${notification}", and if that fails it shows the key.
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$notification)") {
            \.$notificationTitle
            \.$subtitle
            \.$body
            \.$app
        }
    }

    /// Filled by itself with what the trigger passes on, when the action is added right under it.
    @Parameter(title: "intent.logNotification.field.notification", default: "",
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var notification: String

    @Parameter(title: "intent.logNotification.field.title", default: "")
    var notificationTitle: String

    @Parameter(title: "intent.logNotification.field.subtitle", default: "")
    var subtitle: String

    @Parameter(title: "intent.logNotification.field.body", default: "")
    var body: String

    @Parameter(title: "intent.logNotification.field.app", default: "")
    var app: String

    func perform() async throws -> some IntentResult {
        let incoming = IncomingNotification(whole: notification, title: notificationTitle, subtitle: subtitle, body: body, app: app)
        if incoming.isConnectionTest {
            await ShortcutConnection.notifications.confirmTest()
            return .result()
        }
        ShortcutConnection.notifications.markRun(hadText: !incoming.text.isEmpty)
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        let logged = try await AutoLogger(database: database).log(incoming)
        // A payment may settle a recurring bill, and its reminder must stop.
        if logged?.statementId != nil || logged?.transactionId != nil {
            try? await CardReminderScheduler.refresh(database: database)
        }
        await WidgetUpdater.shared.update(from: TransactionStore(database: database))
        return .result()
    }
}

/// Runs from the Wallet "Transaction" automation.
struct LogApplePayIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.logApplePay.title"
    static let description = IntentDescription("intent.logApplePay.description")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "intent.logApplePay.field.amount", default: "")
    var amount: String

    @Parameter(title: "intent.logApplePay.field.merchant", default: "")
    var merchant: String

    @Parameter(title: "intent.logApplePay.field.card", default: "")
    var card: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) at \(\.$merchant) with \(\.$card)")
    }

    func perform() async throws -> some IntentResult {
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        switch try await AutoLogger(database: database).logApplePay(amount: amount, merchant: merchant, card: card) {
        case .connectionTest:
            await ShortcutConnection.applePay.confirmTest()
        case .needsAmount:
            ShortcutConnection.applePay.markRun()
            await ShortcutConnection.askForApplePayAmount(merchant: merchant)
        case .logged:
            ShortcutConnection.applePay.markRun()
            try? await CardReminderScheduler.refresh(database: database)
        }
        await WidgetUpdater.shared.update(from: TransactionStore(database: database))
        return .result()
    }
}
