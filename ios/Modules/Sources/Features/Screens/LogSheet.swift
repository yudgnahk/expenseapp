import SwiftUI

/// The four ways to log: type, speak, photo (receipt or screenshot), or a manual form.
struct LogSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case text, voice, photo, manual
        var id: String { rawValue }
        var titleKey: LocalizedStringKey {
            switch self {
            case .text: "log.mode.text"
            case .voice: "log.mode.voice"
            case .photo: "log.mode.photo"
            case .manual: "log.mode.manual"
            }
        }
    }

    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .text
    @State private var photoLog = PhotoLog()
    @State private var text = ""
    @State private var needsReview = false

    var body: some View {
        NavigationStack {
            Form {
                Picker(selection: $mode) {
                    ForEach(Mode.allCases) { m in Text(m.titleKey, bundle: .module).tag(m) }
                } label: {
                    Text(l: "log.mode")
                }
                .pickerStyle(.segmented)

                switch mode {
                case .text:
                    TextField(text: $text, axis: .vertical) { Text(l: "log.text.placeholder") }
                        .lineLimit(2...6)
                    if needsReview {
                        Text(l: "overview.needsReview").font(.footnote).foregroundStyle(.secondary)
                    }
                case .voice:
                    // TODO(week 4): SpeechAnalyzer on device, then the same text path.
                    Text(l: "log.comingSoon").foregroundStyle(.secondary)
                case .photo:
                    PhotoLogView(model: model, log: photoLog) { dismiss() }
                case .manual:
                    // TODO(week 2): amount keypad, category grid, date, note.
                    Text(l: "log.comingSoon").foregroundStyle(.secondary)
                }
            }
            .onChange(of: ScanInbox.shared.scan?.id, initial: true) { if photoLog.takeWaitingScan() { mode = .photo } }
            .navigationTitle(Text(l: "log.title"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { Text(l: "common.save") }
                        .disabled(mode != .text || text.isEmpty)
                }
            }
        }
    }

    private func save() {
        Task {
            switch await model.quickAdd(text) {
            case .saved: dismiss()
            case .needsReview: needsReview = true
            }
        }
    }
}
