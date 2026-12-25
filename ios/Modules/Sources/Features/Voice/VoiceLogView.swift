import AVFoundation
import Core
import OnDeviceParser
import SwiftUI

/// Speak, check what was understood, save. The sections go inside the log sheet's form.
struct VoiceLogView: View {
    let model: AppModel
    @Bindable var log: VoiceLog
    var startsAtOnce = false
    @AppStorage("voice.language") private var language = VoiceLogView.defaultLanguage
    @FocusState private var isEditing: Bool
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.openURL) private var openURL
    #endif

    private static var defaultLanguage: String {
        Locale.preferredLanguages.contains { $0.hasPrefix("vi") } || Locale.current.region == .vietnam ? "vi-VN" : "en-US"
    }

    var body: some View {
        Section {
            VStack(spacing: 12) {
                microphone
                Text(l: status).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .onAppear {
                if startsAtOnce, !log.wasUsed { log.start(Locale(identifier: language)) }
            }
            .onDisappear { Task { await log.stop() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { Task { await log.stop() } }
            }
            #if os(iOS)
            // A phone call takes the microphone.
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: RunLoop.main)) { _ in
                if log.state == .listening { Task { await log.stop() } }
            }
            #endif
            .onReceive(NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange).receive(on: RunLoop.main)) { _ in
                log.checkMicrophone()
            }
            if let problem = log.problem { problemRow(problem) }
            Picker(selection: $language) {
                Text(verbatim: "Tiếng Việt").tag("vi-VN")
                Text(verbatim: "English").tag("en-US")
            } label: {
                Text(l: "voice.language")
            }
            .disabled(log.state != .idle)
        } footer: {
            Text(l: "voice.privacy")
        }

        if !log.text.isEmpty || isEditing {
            Section {
                TextField(text: $log.text, axis: .vertical) { Text(l: "voice.heard") }
                    .lineLimit(1...6)
                    .focused($isEditing)
                    .disabled(log.state != .idle)
            } header: {
                Text(l: "voice.heard")
            }
            Section {
                if let items = log.items(in: model.primaryCurrency) {
                    ForEach(Array(items.enumerated()), id: \.offset) { row($0.element) }
                } else if log.state == .idle {
                    Text(l: "voice.unclear").foregroundStyle(.secondary)
                }
            } header: {
                Text(l: "voice.willSave")
            }
        }
    }

    private var microphone: some View {
        Button {
            if log.state == .idle { log.start(Locale(identifier: language)) } else { Task { await log.stop() } }
        } label: {
            ZStack {
                Circle().fill(log.state == .listening ? Color.red : .accentColor).frame(width: 84, height: 84)
                switch log.state {
                case .idle: Image(systemName: "mic.fill")
                case .listening: Image(systemName: "stop.fill")
                case .preparing, .finishing: ProgressView().tint(.white)
                }
            }
            .font(.title)
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(log.state == .finishing)
        .accessibilityLabel(Text(l: log.state == .idle ? "voice.start" : "voice.stop"))
    }

    private var status: LocalizedStringKey {
        switch log.state {
        case .idle: log.text.isEmpty ? "voice.hint" : "voice.again"
        case .preparing: "voice.preparing"
        case .listening: "voice.listening"
        case .finishing: "voice.finishing"
        }
    }

    private func row(_ item: SpokenTextParser.Item) -> some View {
        LabeledContent {
            Text(verbatim: item.money.formatted()).monospacedDigit().foregroundStyle(.primary)
        } label: {
            Text(verbatim: item.description)
            if item.daysAgo > 0, let day = Calendar.current.date(byAdding: .day, value: -item.daysAgo, to: Date()) {
                Text(day, format: .dateTime.weekday().day().month())
            }
        }
    }

    @ViewBuilder private func problemRow(_ problem: VoiceLog.Problem) -> some View {
        switch problem {
        case .noMicrophone:
            Text(l: "voice.problem.permission").foregroundStyle(.red)
            #if os(iOS)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text(l: "voice.openSettings")
            }
            #endif
        case .noLanguage: Text(l: "voice.problem.language").foregroundStyle(.red)
        case .noModel: Text(l: "voice.problem.model").foregroundStyle(.red)
        case .oldSystem: Text(l: "voice.problem.oldSystem").foregroundStyle(.red)
        case .failed: Text(l: "voice.problem.failed").foregroundStyle(.red)
        }
    }
}
