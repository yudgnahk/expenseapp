import Core
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    var developerMenu: AnyView?
    @State private var showingPaywall = false

    var body: some View {
        Form {
            Section {
                Picker(selection: $model.primaryCurrency) {
                    ForEach(["VND", "USD", "NZD", "AUD", "EUR"], id: \.self) { code in
                        Text(code).tag(Currency(code: code)!)
                    }
                } label: {
                    Text(l: "settings.primaryCurrency")
                }
                NavigationLink { WalletsView(model: model) } label: { Text(l: "wallet.title") }
            }
            Section {
                NavigationLink { AutoLogSetupView(model: model) } label: { Text(l: "autolog.title") }
                NavigationLink { CardsView(model: model) } label: { Text(l: "cards.title") }
                NavigationLink { NotificationInboxView(model: model) } label: { Text(l: "inbox.title") }
            }
            Section {
                NavigationLink { AppLockView(lock: model.lock) } label: { Text(l: "lock.title") }
                NavigationLink { CSVView(model: model) } label: { Text(l: "csv.title") }
            }
            Section {
                Button { showingPaywall = true } label: { Text(l: "settings.pro") }
            }
            Section {
                // TODO(week 3): Sign in with Apple, account deletion (REVIEW GATE 4).
                Text(l: "settings.account").foregroundStyle(.secondary)
            }
            if let developerMenu {
                // Debug builds only; not translated on purpose.
                Section { developerMenu } header: { Text(verbatim: "Developer") }
            }
        }
        .navigationTitle(Text(l: "settings.title"))
        .sheet(isPresented: $showingPaywall) { PaywallView() }
    }
}
