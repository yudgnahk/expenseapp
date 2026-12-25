import SwiftUI

/// Which shortcuts are connected, and the way into the guide for each. iOS lets an app offer a ready-made shortcut,
/// but only the user can pick the bank apps and switch the automation on.
struct AutoLogSetupView: View {
    @Bindable var model: AppModel
    @State private var guide: ShortcutConnection?
    @State private var lastReceived: Date?
    @State private var lastRuns: [ShortcutConnection: Date] = [:]
    @State private var textIsHidden = false
    @State private var remindersAllowed = false
    @State private var remindersRefused = false

    var body: some View {
        List {
            Section { Text(l: "autolog.intro") }

            Section {
                ForEach(ShortcutConnection.allCases) { kind in row(kind) }
            } footer: {
                if textIsHidden { Text(l: "autolog.textHidden").foregroundStyle(.orange) }
            }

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
        // Also when the guide closes, which is when something has changed.
        .task(id: guide) { await load() }
        .sheet(item: $guide) { ShortcutGuideView(model: model, kind: $0) }
    }

    private func row(_ kind: ShortcutConnection) -> some View {
        Button { guide = kind } label: {
            HStack(spacing: 12) {
                Image(systemName: kind == .applePay ? "wave.3.right.circle.fill" : "bell.badge.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l: kind == .applePay ? "guide.applePay.name" : "guide.notifications.name").font(.headline)
                    Text(status(of: kind)).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: lastRuns[kind] == nil ? "chevron.right" : "checkmark.circle.fill")
                    .foregroundStyle(lastRuns[kind] == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.green))
            }
        }
        .foregroundStyle(.primary)
    }

    private func status(of kind: ShortcutConnection) -> String {
        func at(_ key: String.LocalizationValue, _ date: Date) -> String {
            String(format: L(key), date.formatted(date: .abbreviated, time: .shortened))
        }
        if kind == .notifications, let lastReceived { return at("autolog.lastReceived", lastReceived) }
        if let ran = lastRuns[kind] { return at("autolog.lastRun", ran) }
        return kind == .applePay ? L("autolog.applePay.why") : L("autolog.notifications.why")
    }

    private func load() async {
        lastReceived = await model.lastNotificationDate()
        lastRuns = Dictionary(uniqueKeysWithValues: ShortcutConnection.allCases.compactMap { kind in kind.lastRun.map { (kind, $0) } })
        textIsHidden = ShortcutConnection.textIsHidden
        remindersAllowed = await CardReminderScheduler.isAllowed()
    }

    private func allowReminders() {
        Task {
            remindersAllowed = await CardReminderScheduler.requestPermission()
            remindersRefused = !remindersAllowed
            await model.scheduleReminders()
        }
    }
}
