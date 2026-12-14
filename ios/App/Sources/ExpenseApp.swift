import APIClient
import Features
import Persistence
import SwiftUI

@main
struct ExpenseApp: App {
    @State private var model: AppModel

    init() {
        let database: AppDatabase
        do {
            database = try AppDatabase.makeShared(appGroupID: AppConfig.appGroupID)
        } catch {
            // A database that can't open is unrecoverable for a local-first app.
            fatalError("Could not open the database: \(error)")
        }
        let api = AppConfig.apiBaseURL.map { APIClient(baseURL: $0) }
        _model = State(initialValue: AppModel(store: TransactionStore(database: database), api: api))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}

/// Values from Info.plist, which come from Config/*.xcconfig. No secrets here.
enum AppConfig {
    static var appGroupID: String? {
        Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String
    }

    static var apiBaseURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String).flatMap(URL.init(string:))
    }
}
