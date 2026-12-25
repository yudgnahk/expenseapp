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
        if let shot = ProcessInfo.processInfo.environment["SHOT"] { ShotView(model: model, shot: shot) } else { realBody }
    }

    private var realBody: some View {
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

private struct ShotView: View {
    let model: AppModel
    let shot: String
    var body: some View {
        let p = shot.split(separator: "-")
        if p[0] == "hub" {
            NavigationStack { AutoLogSetupView(model: model) }
        } else {
            let v = ShortcutGuideView(model: model, kind: p[0] == "ap" ? .applePay : .notifications)
            v.at(Int(p[1]) ?? 0, done: p.count > 2)
        }
    }
}
