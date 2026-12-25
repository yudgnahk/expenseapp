import AVFoundation
import Foundation
import Speech

/// Scratch only: what does Apple's on-device Vietnamese model write for spoken amounts?
@main struct Probe {
    static func note(_ s: String) { print("::notice title=Voice probe::\(s)") }

    static func main() async {
        do { try await run() } catch { note("stopped: \(error)") }
    }

    static func run() async throws {
        let dictation = await DictationTranscriber.supportedLocales.map { $0.identifier(.bcp47) }.sorted()
        let general = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }.sorted()
        note("DictationTranscriber vi-VN: \(dictation.contains("vi-VN")) of \(dictation.count); SpeechTranscriber vi-VN: \(general.contains("vi-VN")) of \(general.count)")
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "vi-VN")) else { return note("no vi locale") }
        let first = DictationTranscriber(locale: locale, preset: .shortDictation)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [first]) {
            note("downloading the model")
            try await request.downloadAndInstall()
        }
        note("model status: \(await AssetInventory.status(forModules: [first]))")
        for path in CommandLine.arguments.dropFirst() {
            let said = (try? String(contentsOfFile: path + ".txt", encoding: .utf8)) ?? path
            do {
                let transcriber = DictationTranscriber(locale: locale, preset: .shortDictation)
                let analyzer = SpeechAnalyzer(modules: [transcriber])
                let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
                let reading = Task {
                    var text = ""
                    for try await result in transcriber.results { text += String(result.text.characters) }
                    return text
                }
                if let end = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: end) }
                else { await analyzer.cancelAndFinishNow() }
                note("[\(said.trimmingCharacters(in: .whitespacesAndNewlines))] => [\(try await reading.value)]")
            } catch { note("[\(said)] failed: \(error)") }
        }
    }
}
