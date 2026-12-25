import AppIntents
import WidgetData

/// Opens the app on the log form. For the button in Control Center and on the Lock Screen.
///
/// Compiled into both the app and the widget extension: the extension shows the button, and iOS runs the action in the
/// app only when the app has it too.
struct OpenLogIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.openLog.title"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        LinkInbox.shared.pending = LogLink()
        return .result()
    }
}
