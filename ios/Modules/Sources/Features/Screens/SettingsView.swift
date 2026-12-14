import Core
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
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
            }
            Section {
                Button { showingPaywall = true } label: { Text(l: "settings.pro") }
            }
            Section {
                // TODO(week 3): Sign in with Apple, account deletion (REVIEW GATE 4).
                Text(l: "settings.account").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(Text(l: "settings.title"))
        .sheet(isPresented: $showingPaywall) { PaywallView() }
    }
}
