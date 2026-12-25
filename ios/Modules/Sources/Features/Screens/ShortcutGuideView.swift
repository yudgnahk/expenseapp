import SwiftUI

/// Three pages that take the user from nothing to a shortcut that has run once: add it, switch it on, try it.
///
/// The last two pages are one trip to Shortcuts each, and the button on page two starts the test, so nobody has to
/// come back only to tap Next.
struct ShortcutGuideView: View {
    enum Page: Int, CaseIterable { case add, switchOn, check }

    @Bindable var model: AppModel
    let kind: ShortcutConnection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var page = Page.add
    @State private var testStarted: Date?
    @State private var isConnected = false
    @State private var canNotify = true
    @State private var noShortcutsApp = false

    /// Opens a new, empty shortcut; used until there is an iCloud link.
    private static let newShortcut = URL(string: "shortcuts://create-shortcut")
    private static let shortcutsApp = URL(string: "shortcuts://")

    private var links: ShortcutLinks { model.shortcutLinks }
    private var hasLink: Bool { links.link(for: kind) != nil }
    private var name: String { links.name(of: kind) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                progress
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(l: title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        if page != .add || hasLink {
                            GuidePicture(page: page, kind: kind, shortcutName: name, isConnected: isConnected)
                        }
                        steps
                        if noShortcutsApp { Text(l: "guide.noShortcutsApp").font(.footnote).foregroundStyle(.orange) }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                buttons
            }
            .navigationTitle(Text(l: kind == .applePay ? "guide.applePay.name" : "guide.notifications.name"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Text(l: "common.close") } }
            }
        }
        .task(id: testStarted) { await waitForRun() }
    }

    func at(_ n: Int, done: Bool) -> some View {
        var copy = self
        copy._page = State(initialValue: Page(rawValue: n) ?? .add)
        copy._isConnected = State(initialValue: done)
        return copy
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(Page.allCases, id: \.self) { step in
                Capsule()
                    .fill(step.rawValue <= page.rawValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(height: 4)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .accessibilityElement()
        .accessibilityLabel(Text(String(format: L("guide.progress"), page.rawValue + 1, Page.allCases.count)))
    }

    // MARK: - Words

    private var title: LocalizedStringKey {
        switch page {
        case .add: hasLink ? "guide.add.title" : "guide.manual.title"
        case .switchOn: kind == .applePay ? "guide.switchOn.title" : "guide.apps.title"
        case .check: isConnected ? "guide.check.connected" : "guide.check.waiting"
        }
    }

    /// Full sentences, already in the user's language.
    private var lines: [String] {
        switch (page, kind) {
        case (.add, _) where hasLink:
            [L("guide.add.tap"), L("guide.add.back")]
        case (.add, .applePay):
            [String(format: L("guide.manual.name"), name), L("autolog.applePay.trigger"), L("autolog.applePay.action")]
        case (.add, .notifications):
            [String(format: L("guide.manual.name"), name), L("autolog.manual.trigger"), L("autolog.manual.action"),
             L("autolog.manual.fields"), L("autolog.step.locked")]
        case (.switchOn, .applePay):
            [L("guide.switchOn.toggle"), L("guide.switchOn.confirm")]
        case (.switchOn, .notifications):
            [L("guide.apps.pick"), L("guide.switchOn.toggle"), L("guide.switchOn.confirm")]
        case (.check, .applePay):
            isConnected ? [L("guide.check.applePay.next")] : [L("guide.check.allow"), String(format: L("guide.check.byHand"), name)]
        case (.check, .notifications):
            isConnected
                ? [L("guide.check.notifications.next"), L("autolog.step.previews")]
                : [L("guide.check.allow"), String(format: L("guide.check.byHand"), name)]
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(lines.enumerated()), id: \.element) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if page == .check {
                        Image(systemName: isConnected ? "arrow.turn.down.right" : "lightbulb").foregroundStyle(.secondary)
                    } else {
                        StepNumber(index + 1)
                    }
                    Text(line)
                }
            }
            if page == .check, isConnected, !canNotify {
                Text(l: "autolog.reminders.refused").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Buttons

    private var buttons: some View {
        VStack(spacing: 10) {
            switch page {
            case .add:
                mainButton(hasLink ? "autolog.addShortcut" : "autolog.openShortcuts") {
                    open(links.link(for: kind) ?? Self.newShortcut)
                    page = .switchOn
                }
                quietButton("guide.add.already") { page = .switchOn }
            case .switchOn:
                mainButton("guide.switchOn.done") { runTest() }
                quietButton("autolog.openShortcuts") { open(Self.shortcutsApp) }
            case .check where isConnected:
                mainButton("guide.done") { dismiss() }
            case .check:
                mainButton("guide.check.again") { runTest() }
                quietButton("guide.back") { page = .switchOn }
            }
        }
        .padding()
    }

    private func mainButton(_ key: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(l: key).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
    }

    private func quietButton(_ key: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(l: key) }.font(.subheadline)
    }

    // MARK: - Actions

    private func open(_ url: URL?) {
        guard let url else { return }
        openURL(url) { opened in noShortcutsApp = !opened }
    }

    private func runTest() {
        isConnected = false
        testStarted = Date()
        page = .check
        Task {
            // Asked here, where the reason is on screen: the test answers with a notification. Card reminders need it too.
            canNotify = await CardReminderScheduler.requestPermission()
            open(links.runURL(for: kind))
            await model.scheduleReminders()
        }
    }

    /// The run happens in this app's own process, so its mark can simply be looked at.
    private func waitForRun() async {
        guard let testStarted else { return }
        while !Task.isCancelled, !isConnected {
            if let ran = kind.lastRun, ran >= testStarted {
                withAnimation { isConnected = true }
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

private struct StepNumber: View {
    let number: Int
    init(_ number: Int) { self.number = number }

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.caption.bold())
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(.tint))
    }
}

/// Our own simplified drawing of what the user will see, not a screenshot. The numbers match the steps below it.
private struct GuidePicture: View {
    let page: ShortcutGuideView.Page
    let kind: ShortcutConnection
    let shortcutName: String
    let isConnected: Bool
    @State private var isOn = false

    var body: some View {
        VStack(spacing: 12) {
            switch page {
            case .add: tile
            case .switchOn: switches
            case .check: banner
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.accentColor.opacity(0.12)))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }

    private var tile: some View {
        VStack(spacing: 14) {
            TallyIcon().frame(width: 56, height: 56)
            Text(shortcutName).font(.headline)
            HStack(spacing: 8) {
                Text(l: "guide.picture.addButton")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.tint))
                StepNumber(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(card)
    }

    private var switches: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: kind == .applePay ? "wave.3.right.circle.fill" : "bell.badge.fill").foregroundStyle(.tint)
                Text(l: kind == .applePay ? "guide.picture.anyCard" : "guide.picture.fromApps")
                Spacer()
                if kind == .notifications { StepNumber(1) }
            }
            Divider()
            HStack(spacing: 10) {
                Text(l: "guide.picture.automation")
                Spacer()
                Capsule()
                    .fill(isOn ? Color.green : Color.secondary.opacity(0.3))
                    .frame(width: 46, height: 28)
                    .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(.white).padding(3) }
                StepNumber(kind == .applePay ? 1 : 2)
            }
        }
        .font(.subheadline)
        .padding(16)
        .background(card)
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeInOut(duration: 0.4)) { isOn = true }
        }
    }

    private var banner: some View {
        HStack(spacing: 12) {
            TallyIcon().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(l: kind == .applePay ? "connected.applePay.title" : "connected.notifications.title").font(.subheadline.bold())
                Text(l: "guide.picture.nothingLogged").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isConnected {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
            } else {
                ProgressView()
            }
        }
        .padding(14)
        .background(card)
        .opacity(isConnected ? 1 : 0.6)
    }

    private var card: some View { RoundedRectangle(cornerRadius: 14).fill(.background) }
}

/// The app icon's tally marks, drawn again so the module does not need the app's assets (scripts/make-icon.py).
private struct TallyIcon: View {
    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            let line = StrokeStyle(lineWidth: side * 0.075, lineCap: .round)
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.22).fill(Color(hex: "#0B6048") ?? .green)
                Path { path in
                    for x in [0.29, 0.43, 0.57, 0.71] {
                        path.move(to: CGPoint(x: side * x, y: side * 0.28))
                        path.addLine(to: CGPoint(x: side * x, y: side * 0.72))
                    }
                }
                .stroke(Color(hex: "#FFFAEB") ?? .white, style: line)
                Path { path in
                    path.move(to: CGPoint(x: side * 0.19, y: side * 0.64))
                    path.addLine(to: CGPoint(x: side * 0.81, y: side * 0.36))
                }
                .stroke(Color(hex: "#FFC43D") ?? .yellow, style: line)
            }
            .frame(width: side, height: side)
        }
    }
}

#Preview {
    ShortcutGuideView(model: .preview(), kind: .notifications)
}
