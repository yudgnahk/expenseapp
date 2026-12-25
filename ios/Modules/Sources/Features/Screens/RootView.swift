import SwiftUI

/// Tabs for Overview, History and Reports, with the log button always one tap away.
public struct RootView: View {
    @Bindable var model: AppModel
    @State private var showingLog = false
    @Environment(\.scenePhase) private var scenePhase
    /// Debug builds pass developer tools (the week 1 spike lab); shown at the end of Settings.
    let developerMenu: AnyView?

    public init(model: AppModel, developerMenu: AnyView? = nil) {
        self.model = model
        self.developerMenu = developerMenu
    }

    private var showingOnboarding: Binding<Bool> {
        Binding(get: { !model.hasCompletedOnboarding }, set: { model.hasCompletedOnboarding = !$0 })
    }

    public var body: some View {
        Group {
            // Before the first unlock the screens are not made at all, so nothing can show for a moment.
            if model.lock.hasOpened { screens } else { Color.clear }
        }
        #if os(iOS)
        .background(LockShield(lock: model.lock, isShown: model.lock.hidesApp))
        #endif
    }

    private var screens: some View {
        TabView {
            NavigationStack { OverviewView(model: model, showingLog: $showingLog) }
                .tabItem { Label { Text(l: "tab.overview") } icon: { Image(systemName: "house") } }
            NavigationStack { HistoryView(model: model) }
                .tabItem { Label { Text(l: "tab.history") } icon: { Image(systemName: "list.bullet") } }
            NavigationStack { ReportsView(model: model) }
                .tabItem { Label { Text(l: "tab.reports") } icon: { Image(systemName: "chart.pie") } }
            NavigationStack { SettingsView(model: model, developerMenu: developerMenu) }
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await model.refreshAutoLog() } }
        }
    }
}

#Preview {
    RootView(model: .preview())
}
