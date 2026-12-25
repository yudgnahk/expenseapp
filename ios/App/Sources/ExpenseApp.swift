import APIClient
import AutoLog
import Features
import Persistence
#if DEBUG
import Spikes
#endif
import SwiftUI

@main
struct ExpenseApp: App {
    @State private var model: AppModel
    private let database: AppDatabase

    init() {
        let database: AppDatabase
        do {
            database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        } catch {
            // A database that can't open is unrecoverable for a local-first app.
            fatalError("Could not open the database: \(error)")
        }
        self.database = database
        WidgetUpdater.shared.start(TransactionStore(database: database))
        let api = AppConfig.apiBaseURL.map { APIClient(baseURL: $0) }
        _model = State(initialValue: AppModel(
            store: TransactionStore(database: database), api: api, autoLogger: AutoLogger(database: database),
            shortcutLinks: AppConfig.shortcutLinks))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model, developerMenu: developerMenu)
        }
    }
}

extension ExpenseApp {
    private var developerMenu: AnyView? {
        #if DEBUG
        guard let dir = try? AppDatabase.sharedDirectory(appGroupID: AppConfig.appGroupID) else { return nil }
        return AnyView(NavigationLink {
            SpikeLabView(database: database, sharedDirectory: dir)
        } label: {
            Text(verbatim: "Week 1 spikes")
        })
        #else
        return nil
        #endif
    }
}

/// Values from Info.plist, which come from Config/*.xcconfig. No secrets here.
enum AppConfig {
    /// Nil when the build sets no App Group, as the sideload build does: the database then lives
    /// in the app's own Application Support folder.
    static var appGroupID: String? {
        nonEmpty(Bundle.main.object(forInfoDictionaryKey: "AppGroupID"))
    }

    /// Nil when the build sets no server, as the sideload build does: the app then works on-device only.
    static var apiBaseURL: URL? {
        nonEmpty(Bundle.main.object(forInfoDictionaryKey: "APIBaseURL")).flatMap(URL.init(string:))
    }

    /// Set in Config/Base.xcconfig. Only real iCloud shortcut links count; anything else hides the button.
    static var shortcutLinks: ShortcutLinks {
        func link(_ key: String) -> URL? {
            nonEmpty(Bundle.main.object(forInfoDictionaryKey: key)).flatMap(URL.init(string:)).flatMap {
                $0.scheme == "https" && $0.host() == "www.icloud.com" && $0.path().hasPrefix("/shortcuts/") ? $0 : nil
            }
        }
        return ShortcutLinks(
            notifications: link("NotificationShortcutURL"), applePay: link("ApplePayShortcutURL"),
            appName: nonEmpty(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName")) ?? "ExpenseApp",
            returnURL: nonEmpty(Bundle.main.object(forInfoDictionaryKey: "AppURLScheme")).flatMap { URL(string: $0 + "://shortcut") })
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }
}
