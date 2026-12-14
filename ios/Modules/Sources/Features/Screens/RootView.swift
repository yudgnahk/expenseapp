import SwiftUI

/// Tabs for Overview, History and Reports, with the log button always one tap away.
public struct RootView: View {
    @Bindable var model: AppModel
    @State private var showingLog = false

    public init(model: AppModel) {
        self.model = model
    }

    private var showingOnboarding: Binding<Bool> {
        Binding(get: { !model.hasCompletedOnboarding }, set: { model.hasCompletedOnboarding = !$0 })
    }

    public var body: some View {
        TabView {
            NavigationStack { OverviewView(model: model, showingLog: $showingLog) }
                .tabItem { Label { Text(l: "tab.overview") } icon: { Image(systemName: "house") } }
            NavigationStack { HistoryView(model: model) }
                .tabItem { Label { Text(l: "tab.history") } icon: { Image(systemName: "list.bullet") } }
            NavigationStack { ReportsView(model: model) }
                .tabItem { Label { Text(l: "tab.reports") } icon: { Image(systemName: "chart.pie") } }
            NavigationStack { SettingsView(model: model) }
                .tabItem { Label { Text(l: "tab.settings") } icon: { Image(systemName: "gearshape") } }
        }
        .sheet(isPresented: $showingLog) {
            LogSheet(model: model)
        }
        #if os(iOS)
        .fullScreenCover(isPresented: showingOnboarding) {
            OnboardingView(model: model)
        }
        #endif
        .task { await model.start() }
    }
}

#Preview {
    RootView(model: .preview())
}
