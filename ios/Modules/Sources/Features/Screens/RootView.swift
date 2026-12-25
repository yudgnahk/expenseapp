import SwiftUI
import WidgetData

/// Tabs for Overview, History and Reports, with the log button always one tap away.
public struct RootView: View {
    @Bindable var model: AppModel
    @State private var showingLog = false
    @State private var isReady = false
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
        ZStack {
            // Before the first unlock the screens are not made at all, so nothing can show for a moment.
            if model.lock.hasOpened { screens } else { Color.clear }
        }
        #if os(iOS)
        .background(LockShield(lock: model.lock))
        #endif
        // Here and not on the screens: behind the lock there are none yet, and the link would be lost.
        .onOpenURL { url in
            if let link = LogLink(url) { LinkInbox.shared.pending = link }
        }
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
        .fullScreenCover(isPresented: showingOnboarding, onDismiss: showWaitingLink) {
            OnboardingView(model: model)
        }
        #endif
        .task {
            await model.start()
            isReady = true
            showWaitingLink()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                model.updateWidgets()
                Task { await model.refreshAutoLog() }
            }
        }
        .onChange(of: LinkInbox.shared.pending) { showWaitingLink() }
        .onChange(of: model.lock.isOn) { model.updateWidgets() }
    }

    /// A widget asked for the log form. The form takes the link from the inbox.
    private func showWaitingLink() {
        guard isReady, model.hasCompletedOnboarding, LinkInbox.shared.pending != nil else { return }
        showingLog = true
    }
}

#Preview {
    RootView(model: .preview())
}
