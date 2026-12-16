#if DEBUG
import AppIntents
import Foundation
import Persistence
import Spikes
import UIKit

// Week 1 spikes 1 and 2 (docs/spikes/week1.md). Debug builds only; deleted once 1.0 scope is set.
// Shortcuts automations call these with whatever the trigger passes, and they record it raw.

/// Spike 1: run from an iOS 27 "when a notification arrives" automation, if iOS offers one.
struct LogBankNotificationSpikeIntent: AppIntent {
    static let title: LocalizedStringResource = "Spike: Log Bank Notification"
    static var description: IntentDescription {
        IntentDescription("Records a bank notification's text and saves the amount it finds.")
    }

    @Parameter(title: "Title", default: "")
    var notificationTitle: String

    @Parameter(title: "Body", default: "")
    var body: String

    @Parameter(title: "App", default: "")
    var appName: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await SpikeIntentRunner.record(
            .notification,
            raw: ["title": notificationTitle, "body": body, "app": appName],
            amountText: notificationTitle + "\n" + body, merchant: nil)
        return .result(dialog: IntentDialog(stringLiteral: outcome))
    }
}

/// Spike 2: run from a Shortcuts "Transaction" (Wallet) automation.
struct LogApplePaySpikeIntent: AppIntent {
    static let title: LocalizedStringResource = "Spike: Log Apple Pay"
    static var description: IntentDescription {
        IntentDescription("Records what the Wallet transaction automation passes and saves it.")
    }

    @Parameter(title: "Amount", default: "")
    var amount: String

    @Parameter(title: "Merchant", default: "")
    var merchant: String

    @Parameter(title: "Card or Pass", default: "")
    var card: String

    @Parameter(title: "Name", default: "")
    var name: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await SpikeIntentRunner.record(
            .applepay,
            raw: ["amount": amount, "merchant": merchant, "card": card, "name": name],
            amountText: amount, merchant: merchant)
        return .result(dialog: IntentDialog(stringLiteral: outcome))
    }
}

enum SpikeIntentRunner {
    static func record(_ spike: AutomationRecorder.Spike, raw: [String: String],
                       amountText: String, merchant: String?) async -> String {
        let context = await MainActor.run { () -> [String: String] in
            let state: String = switch UIApplication.shared.applicationState {
            case .active: "active"
            case .inactive: "inactive"
            case .background: "background"
            @unknown default: "unknown"
            }
            return [
                "app_state": state,
                "protected_data_available": UIApplication.shared.isProtectedDataAvailable ? "yes" : "no (locked)",
            ]
        }
        let dir = try? AppDatabase.sharedDirectory(appGroupID: AppConfig.appGroupID)
        let log = SpikeLog(directory: dir ?? FileManager.default.temporaryDirectory)
        var fields = context
        var database: AppDatabase?
        do {
            database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        } catch {
            fields["db_open_error"] = String(describing: error)
        }
        let outcome = await AutomationRecorder(log: log, database: database)
            .record(spike, raw: raw, amountText: amountText, merchant: merchant, context: fields)
        guard let money = outcome.money else { return "Spike: no amount found" }
        let saved = outcome.saved ? "saved" : "not saved: \(outcome.error ?? "")"
        return "Spike: \(money.minor) \(money.currency.code), \(saved)"
    }
}
#endif
