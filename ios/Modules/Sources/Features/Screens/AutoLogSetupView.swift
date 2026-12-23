import SwiftUI

/// Setting up the iPhone automations. iOS lets an app open Shortcuts and offer a ready-made shortcut,
/// but only the user can pick the bank apps and switch the automation on.
struct AutoLogSetupView: View {
    @Bindable var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var lastReceived: Date?
    @State private var remindersAllowed = false
    @State private var remindersRefused = false

    /// Opens a new, empty shortcut; used until there is an iCloud link.
    private static let newShortcut = URL(string: "shortcuts://create-shortcut")

    var body: some View {
        List {
            Section {
                Text(l: "autolog.intro")
                if let lastReceived {
                    Label {
                        Text(String(format: L("autolog.lastReceived"), lastReceived.formatted(date: .abbreviated, time: .shortened)))
                    } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                } else {
                    Label { Text(l: "autolog.nothingYet") } icon: { Image(systemName: "circle.dotted") }
                        .foregroundStyle(.secondary)
                }
            }

            section(header: "autolog.notifications.header", link: model.shortcutLinks.notifications,
                    linkSteps: ["autolog.link.add", "autolog.link.apps",
                                "autolog.step.switchOn", "autolog.step.locked", "autolog.step.previews"],
                    manualSteps: ["autolog.manual.trigger", "autolog.manual.action", "autolog.manual.fields",
                                  "autolog.step.switchOn", "autolog.step.locked", "autolog.step.previews"])

            section(header: "autolog.applePay.header", link: model.shortcutLinks.applePay,
                    linkSteps: ["autolog.link.add", "autolog.applePay.cards", "autolog.step.switchOn"],
                    manualSteps: ["autolog.applePay.trigger", "autolog.applePay.action", "autolog.step.switchOn"])

            Section {
                if remindersAllowed {
                    Label { Text(l: "autolog.reminders.on") } icon: { Image(systemName: "bell.fill") }
                } else if remindersRefused {
                    Text(l: "autolog.reminders.refused").foregroundStyle(.secondary)
                } else {
                    Button { allowReminders() } label: { Text(l: "autolog.reminders.allow") }
                }
            } header: {
                Text(l: "autolog.reminders.header")
            } footer: {
                Text(l: "autolog.reminders.footer")
            }

            Section { Text(l: "autolog.privacy").font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle(Text(l: "autolog.title"))
        .task {
            lastReceived = await model.lastNotificationDate()
            remindersAllowed = await CardReminderScheduler.isAllowed()
        }
    }

    private func section(header: LocalizedStringKey, link: URL?, linkSteps: [String], manualSteps: [String]) -> some View {
        Section {
            if let url = link ?? Self.newShortcut {
                Button { openURL(url) } label: {
                    Label { Text(l: link == nil ? "autolog.openShortcuts" : "autolog.addShortcut") } icon: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                }
            }
            ForEach(Array((link == nil ? manualSteps : linkSteps).enumerated()), id: \.offset) { index, key in
                Label { Text(l: LocalizedStringKey(key)) } icon: { Image(systemName: "\(index + 1).circle") }
            }
        } header: {
            Text(l: header)
        }
    }

    private func allowReminders() {
        Task {
            remindersAllowed = await CardReminderScheduler.requestPermission()
            remindersRefused = !remindersAllowed
            await model.scheduleReminders()
        }
    }
}
