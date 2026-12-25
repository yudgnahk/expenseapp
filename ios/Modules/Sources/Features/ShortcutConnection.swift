import Foundation
import UserNotifications

/// The two shortcuts the user can add. Remembers when each last ran, so the guide can show that it works.
public enum ShortcutConnection: String, CaseIterable, Identifiable, Sendable {
    /// First: it has the fewest steps, with no app to pick.
    case applePay
    case notifications

    public var id: String { rawValue }

    private var runKey: String { "shortcut.lastRun." + rawValue }
    private static let hiddenTextKey = "shortcut.lastRunWithoutText"

    /// Any run counts, by hand or by itself.
    var lastRun: Date? { UserDefaults.standard.object(forKey: runKey) as? Date }

    /// A notification came whose text was empty, and none with text since: iOS hides it, or the boxes are not filled.
    static var textIsHidden: Bool { UserDefaults.standard.object(forKey: hiddenTextKey) != nil }

    public func markRun(hadText: Bool = true) {
        UserDefaults.standard.set(Date(), forKey: runKey)
        guard self == .notifications else { return }
        if hadText {
            UserDefaults.standard.removeObject(forKey: Self.hiddenTextKey)
        } else {
            UserDefaults.standard.set(Date(), forKey: Self.hiddenTextKey)
        }
    }

    /// The user ran the shortcut by hand. Says so, because Shortcuts itself shows nothing.
    public func confirmTest() async {
        UserDefaults.standard.set(Date(), forKey: runKey)
        // The Apple Pay text also covers a real payment for which Wallet sent nothing: the app cannot tell the two apart.
        await Self.show(
            id: "connected." + rawValue,
            title: self == .applePay ? L("connected.applePay.title") : L("connected.notifications.title"),
            body: self == .applePay ? L("connected.applePay.body") : L("connected.notifications.body"))
    }

    /// The user has just paid, so ask while they remember the amount.
    public static func askForApplePayAmount(merchant: String) async {
        let shop = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        await show(id: "applePay.amount." + UUID().uuidString, title: L("applePay.noAmount.title"),
                   body: shop.isEmpty ? L("applePay.noAmount.body") : String(format: L("applePay.noAmount.bodyAt"), shop))
    }

    private static func show(id: String, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // Without permission iOS drops it; the app still shows the result when it is opened.
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

/// Where each shortcut comes from and how the guide runs it. The names must match the shared shortcuts exactly.
public struct ShortcutLinks: Sendable {
    /// iCloud links that add the ready-made shortcuts. Nil until the owner has made them on an iPhone.
    public var notifications: URL?
    public var applePay: URL?
    var appName: String
    /// Shortcuts opens this when a run ends, which brings the user back here.
    var returnURL: URL?

    public init(notifications: URL? = nil, applePay: URL? = nil, appName: String = "ExpenseApp", returnURL: URL? = nil) {
        self.notifications = notifications
        self.applePay = applePay
        self.appName = appName
        self.returnURL = returnURL
    }

    func link(for kind: ShortcutConnection) -> URL? { kind == .applePay ? applePay : notifications }

    func name(of kind: ShortcutConnection) -> String { appName + (kind == .applePay ? " Apple Pay" : " Bank") }

    /// Apple's documented x-callback address for running a shortcut by name.
    func runURL(for kind: ShortcutConnection) -> URL? {
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "x-callback-url"
        parts.path = "/run-shortcut"
        parts.queryItems = [URLQueryItem(name: "name", value: name(of: kind))]
        if let back = returnURL?.absoluteString {
            parts.queryItems? += ["x-success", "x-cancel", "x-error"].map { URLQueryItem(name: $0, value: back) }
        }
        return parts.url
    }
}
