import AppIntents
import AutoLog
import BankNotifications
import Features
import Foundation
import Persistence

// Shortcuts automations run these in the background, often on a locked phone. They return nothing:
// a result would be shown, or could start another automation. Setup: docs/huong-dan-tu-dong-ghi.md.

/// Runs from the "Notification" automation for the user's bank, wallet and shopping apps.
struct LogNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.logNotification.title"
    static let description = IntentDescription("intent.logNotification.description")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "intent.logNotification.field.title", default: "")
    var notificationTitle: String

    @Parameter(title: "intent.logNotification.field.subtitle", default: "")
    var subtitle: String

    @Parameter(title: "intent.logNotification.field.body", default: "")
    var body: String

    @Parameter(title: "intent.logNotification.field.app", default: "")
    var app: String

    func perform() async throws -> some IntentResult {
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        let logged = try await AutoLogger(database: database).log(
            IncomingNotification(title: notificationTitle, subtitle: subtitle, body: body, app: app, receivedAt: Date()))
        if logged?.statementId != nil {
            try? await CardReminderScheduler.refresh(database: database)
        }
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

    func perform() async throws -> some IntentResult {
        let database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        try await AutoLogger(database: database).logApplePay(amount: amount, merchant: merchant, card: card)
        return .result()
    }
}
