import SwiftUI

/// Tabs for Overview, History and Reports, with the log button always one tap away.
public struct RootView: View {
    @Bindable var model: AppModel
    @State private var showingLog = false
    @State private var startsWithVoice = false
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
            LogSheet(model: model, startsWithVoice: startsWithVoice)
        }
        .onChange(of: showingLog) { _, isShown in if !isShown { startsWithVoice = false } }
        #if os(iOS)
        .fullScreenCover(isPresented: showingOnboarding, onDismiss: openVoiceIfAsked) {
            OnboardingView(model: model)
        }
        #endif
        .task { await model.start() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await model.refreshAutoLog() } }
            openVoiceIfAsked()
        }
        .onChange(of: VoiceRequest.shared.isWaiting, initial: true) { openVoiceIfAsked() }
    }

    /// The microphone works only once the app is on screen. An open log sheet stays as it is.
    private func openVoiceIfAsked() {
        guard scenePhase == .active, VoiceRequest.shared.isWaiting else { return }
        if !model.hasCompletedOnboarding {
            // They set up a shortcut, so they know the app. The sheet can only open once the welcome screen has closed;
            // when that never appeared, nothing tells us, so look again a moment later.
            model.hasCompletedOnboarding = true
            Task {
                try? await Task.sleep(for: .seconds(1))
                openVoiceIfAsked()
            }
        } else if VoiceRequest.shared.take(), !showingLog {
            (startsWithVoice, showingLog) = (true, true)
        }
    }
}

#Preview {
    RootView(model: .preview())
}
