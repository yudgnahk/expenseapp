#if os(iOS)
import Persistence
import SwiftUI

/// Debug-only menu of the week 1 spikes. Each row answers one question in docs/spikes/week1.md.
public struct SpikeLabView: View {
    let database: AppDatabase
    let log: SpikeLog
    @State private var report = ""

    public init(database: AppDatabase, sharedDirectory: URL) {
        self.database = database
        self.log = SpikeLog(directory: sharedDirectory)
    }

    public var body: some View {
        List {
            Section {
                NavigationLink("1. Bank notification automation (iOS 27)") {
                    AutomationEventsView(log: log, spike: "notification", help: Self.notificationHelp)
                }
                NavigationLink("2. Apple Pay automation") {
                    AutomationEventsView(log: log, spike: "applepay", help: Self.applePayHelp)
                }
                NavigationLink("3. Receipt and screenshot OCR") { OCRSpikeView(log: log) }
                NavigationLink("4. Vietnamese speech") { SpeechSpikeView(log: log) }
                NavigationLink("6. Shared database") { DatabaseSpikeView(log: log) }
            } footer: {
                Text(verbatim: "Spike 5 (LLM accuracy) runs on the backend: see eval/README.md.")
            }
            Section {
                ShareLink(item: report.isEmpty ? "No spike results yet." : report) {
                    Label { Text(verbatim: "Share all results as text") } icon: { Image(systemName: "square.and.arrow.up") }
                }
                Button(role: .destructive) {
                    try? log.clear()
                    report = ""
                } label: {
                    Text(verbatim: "Clear the spike log")
                }
            }
        }
        .navigationTitle(Text(verbatim: "Week 1 spikes"))
        .onAppear { report = log.report() }
    }

    static let notificationHelp = """
        Shortcuts > Automation > New: look for a trigger that runs when a notification arrives \
        from an app. Pick your bank app, choose "Run Immediately", and add the action \
        "Spike: Log Bank Notification". Pass the notification's title, body and app name.
        """

    static let applePayHelp = """
        Shortcuts > Automation > New > Transaction (Wallet). Pick your cards, choose \
        "Run Immediately", and add the action "Spike: Log Apple Pay". Pass Amount, Merchant, \
        Card or Pass and Name from the Shortcut Input.
        """
}

/// The raw values each automation run passed, newest first.
struct AutomationEventsView: View {
    let log: SpikeLog
    let spike: String
    let help: String
    @State private var events: [SpikeEvent] = []

    var body: some View {
        List {
            Section { Text(verbatim: help).font(.footnote) }
            if events.isEmpty {
                Text(verbatim: "No runs yet. Trigger the automation, then come back.")
                    .foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                Section(event.at.formatted(date: .abbreviated, time: .standard)) {
                    ForEach(event.fields.keys.sorted(), id: \.self) { key in
                        LabeledContent { Text(verbatim: event.fields[key] ?? "").textSelection(.enabled) } label: {
                            Text(verbatim: key).font(.caption.monospaced())
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: spike))
        .refreshable { events = log.events(spike: spike) }
        .onAppear { events = log.events(spike: spike) }
    }
}
#endif
