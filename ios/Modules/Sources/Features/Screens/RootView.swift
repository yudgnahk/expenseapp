import SwiftUI
import WidgetData

/// Tabs for Overview, History and Reports, with the log button always one tap away.
public struct RootView: View {
    @Bindable var model: AppModel
    @State private var showingLog = false
    @State private var isReady = false
    /// Set when the log sheet is opened to speak.
    @State private var voiceAskedAt: Date?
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
        // A scan that found the sheet in use waits until it closes.
        .sheet(isPresented: $showingLog, onDismiss: openWhatWaits) {
            LogSheet(model: model, voiceAskedAt: voiceAskedAt)
        }
        .onChange(of: showingLog) { _, isShown in if !isShown { voiceAskedAt = nil } }
        #if os(iOS)
        .fullScreenCover(isPresented: showingOnboarding, onDismiss: openWhatWaits) {
            OnboardingView(model: model)
        }
        #endif
        .task {
            await model.start()
            isReady = true
            openWhatWaits()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                model.updateWidgets()
                Task { await model.refreshAutoLog() }
            }
            openWhatWaits()
        }
        .onChange(of: LinkInbox.shared.pending) { openWhatWaits() }
        .onChange(of: VoiceRequest.shared.isWaiting) { openWhatWaits() }
        .onChange(of: ScanInbox.shared.scan?.id) { openWhatWaits() }
        .onChange(of: model.lock.hidesApp) { openWhatWaits() }
        .onChange(of: model.lock.isOn) { model.updateWidgets() }
    }

    /// A widget, Siri, Back Tap or the screenshot shortcut asked for the log form before it could open: the app was starting,
    /// locked, or not yet in front. The microphone works only once the app is on screen.
    private func openWhatWaits() {
        guard isReady, scenePhase == .active, !model.lock.hidesApp else { return }
        let hasVoice = VoiceRequest.shared.isWaiting, hasScan = ScanInbox.shared.hasFreshScan
        guard model.hasCompletedOnboarding else {
            if hasVoice || hasScan { skipOnboarding() }
            return
        }
        if hasVoice, let askedAt = VoiceRequest.shared.take(), !showingLog {
            // An open log sheet stays as it is. A widget tapped before this must not take the new one over.
            LinkInbox.shared.pending = nil
            (voiceAskedAt, showingLog) = (askedAt, true)
        } else if hasScan || LinkInbox.shared.hasFresh() {
            // The form takes either from its inbox.
            showingLog = true
        }
    }

    /// They set up a shortcut, so they know the app. The sheet can only open once the welcome screen has closed;
    /// when that never appeared, nothing tells us, so look again a moment later.
    private func skipOnboarding() {
        model.hasCompletedOnboarding = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            openWhatWaits()
        }
    }
}

#Preview {
    RootView(model: .preview())
}
