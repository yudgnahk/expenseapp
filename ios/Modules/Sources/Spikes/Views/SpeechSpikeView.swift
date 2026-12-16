#if os(iOS)
import SwiftUI

/// Read the sample sentences aloud and compare what comes back.
struct SpeechSpikeView: View {
    @State private var spike: SpeechSpike

    init(log: SpikeLog) {
        _spike = State(initialValue: SpeechSpike(log: log))
    }

    var body: some View {
        List {
            Section {
                ForEach(spike.status, id: \.0) { row in
                    LabeledContent { Text(verbatim: row.1) } label: { Text(verbatim: row.0).font(.footnote) }
                }
            }
            Section {
                Toggle(isOn: $spike.useOnDevice) { Text(verbatim: "On-device only") }
                Button {
                    if spike.isRecording {
                        Task { await spike.stopAndTranscribe() }
                    } else {
                        try? spike.startRecording()
                    }
                } label: {
                    Label { Text(verbatim: spike.isRecording ? "Stop and transcribe" : "Start recording") } icon: {
                        Image(systemName: spike.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                    }
                }
            } footer: {
                Text(verbatim: "Turn off \"On-device only\" to try Apple's server recognition for comparison.")
            }
            Section {
                ForEach(SpeechSpike.phrases, id: \.self) { Text(verbatim: $0) }
            } header: {
                Text(verbatim: "Read these one at a time")
            }
            ForEach(spike.attempts) { attempt in
                Section(attempt.onDevice ? "On device" : "Server") {
                    Text(verbatim: attempt.error ?? attempt.transcript)
                    LabeledContent { Text(verbatim: attempt.amounts.isEmpty ? "none" : attempt.amounts) } label: {
                        Text(verbatim: "Amounts found")
                    }
                    LabeledContent { Text(verbatim: String(format: "%.1f s", attempt.seconds)) } label: { Text(verbatim: "Time") }
                }
            }
        }
        .navigationTitle(Text(verbatim: "Speech vi-VN"))
        .task { await spike.checkSupport() }
    }
}
#endif
