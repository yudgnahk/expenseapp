import Persistence
import SwiftUI
import WidgetData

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
    /// Opened from Siri, Back Tap or Spotlight to speak: listens right away.
    var startsWithVoice = false
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .text
    @State private var photoLog = PhotoLog()
    @State private var text = ""
    @State private var voice = VoiceLog()
    @State private var needsReview = false
    @State private var draft = TransactionDraft(currency: .vnd)
    @State private var isTypingAmount = true
    @State private var notSaved = false
    @State private var isSaving = false
    /// When the sheet opened, which is also the date its empty entry got.
    @State private var openedAt: Date?
    /// The sheet opens the way the user last logged.
    @AppStorage("log.lastMode") private var lastMode: Mode = .text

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
                    if notSaved { Text(l: "common.notSaved").foregroundStyle(.red) }
                    VoiceLogView(model: model, log: voice, startsAtOnce: startsWithVoice)
                case .photo:
                    PhotoLogView(model: model, log: photoLog) {
                        lastMode = .photo
                        dismiss()
                    }
                case .manual:
                    if notSaved { Text(l: "common.notSaved").foregroundStyle(.red) }
                    EntryFields(model: model, draft: $draft, isTypingAmount: $isTypingAmount)
                }
            }
            .amountKeypad($draft.amount, isShown: mode == .manual && isTypingAmount) { isTypingAmount = false }
            .onAppear {
                guard openedAt == nil else { return }
                mode = startsWithVoice ? .voice : lastMode
                draft = model.newDraft()
                openedAt = draft.occurredAt
                takeLink()
                takeScan()
            }
            .onChange(of: LinkInbox.shared.pending) { takeLink() }
            .onChange(of: ScanInbox.shared.scan?.id) { takeScan() }
            // A swipe down must not throw away what was typed; Cancel does.
            .interactiveDismissDisabled(!text.isEmpty || !voice.text.isEmpty || draft.amount.money != nil || !photoLog.picks.isEmpty)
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
                        .disabled(!canSave || isSaving)
                }
            }
        }
    }

    private var canSave: Bool {
        switch mode {
        case .text: !text.isEmpty
        case .manual: draft.amount.money != nil
        case .voice: voice.state == .idle && voice.items(in: model.primaryCurrency) != nil
        case .photo: false
        }
    }

    /// From a widget: straight to the keypad, with the category chosen. What was already typed here is kept.
    private func takeLink() {
        guard let link = LinkInbox.shared.take(), text.isEmpty, draft.amount.money == nil else { return }
        // The empty sheet may have been open since yesterday. A date the user picked stays.
        if draft.occurredAt == openedAt {
            draft.occurredAt = Date()
            openedAt = draft.occurredAt
        }
        guard let category = model.category(for: link.categoryId), category.kind == .expense else { return }
        mode = .manual
        isTypingAmount = true
        draft.setKind(.expense)
        draft.categoryId = category.id
    }

    /// The screenshot shortcut found something that only the user can settle.
    private func takeScan() {
        if photoLog.takeWaitingScan() { mode = .photo }
    }

    private func save() {
        lastMode = mode
        isSaving = true
        Task {
            // Stays "saving" once saved: a second tap while the sheet closes must not add the entry again.
            if mode == .manual || mode == .voice {
                let spoken = voice.items(in: model.primaryCurrency) ?? []
                notSaved = mode == .manual ? !(await model.add(draft)) : !(await model.add(spoken))
                if notSaved { isSaving = false } else { dismiss() }
                return
            }
            switch await model.quickAdd(text) {
            case .saved: dismiss()
            case .needsReview:
                needsReview = true
                isSaving = false
            }
        }
    }
}
