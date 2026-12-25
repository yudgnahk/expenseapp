import AVFoundation
import Speech

/// Turns live speech into text on this phone. Audio is never sent anywhere and never saved.
///
/// `DictationTranscriber` only has languages that run on the device, Vietnamese among them; `SpeechTranscriber`
/// has no Vietnamese. The first use of a language downloads its model from Apple, once.
@available(iOS 26, macOS 26, *)
@MainActor
final class SpeechListener {
    enum Failure: Error { case noMicrophone, noLanguage, noModel }

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var audio: AsyncStream<AnalyzerInput>.Continuation?
    private var reading: Task<Void, Never>?

    /// False when the system stopped it, such as after a change of headphones.
    var isListening: Bool { engine.isRunning }

    /// Returns once it is listening. `onText` gets everything said so far, each time it changes.
    func start(_ language: Locale, onText: @escaping @MainActor (String) -> Void,
               onFailure: @escaping @MainActor () -> Void) async throws {
        guard await AVAudioApplication.requestRecordPermission(), await Self.requestSpeechPermission() else {
            throw Failure.noMicrophone
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language) else { throw Failure.noLanguage }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        do {
            try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
        } catch {
            throw Failure.noModel
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Failure.noModel }
        try Task.checkCancellation()

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (input, audio) = AsyncStream.makeStream(of: AnalyzerInput.self)
        (self.analyzer, self.audio) = (analyzer, audio)
        reading = Task {
            var settled = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal { settled += text }
                    onText(result.isFinal ? settled : settled + text)
                }
            } catch {
                if !Task.isCancelled { onFailure() }
            }
        }
        try await analyzer.start(inputSequence: input)
        try Task.checkCancellation()

        #if os(iOS)
        try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        let native = engine.inputNode.outputFormat(forBus: 0)
        guard native.sampleRate > 0, let converter = AVAudioConverter(from: native, to: format) else { throw Failure.noMicrophone }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: native, block: Self.tap(converter, format, audio))
        engine.prepare()
        try engine.start()
    }

    /// Returns when the last words are in.
    func stop() async {
        closeMicrophone()
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            await analyzer?.cancelAndFinishNow()
            reading?.cancel()
        }
        await reading?.value
        reading = nil
        analyzer = nil
    }

    /// Stops at once and drops what was not read yet.
    func cancel() async {
        closeMicrophone()
        reading?.cancel()
        reading = nil
        await analyzer?.cancelAndFinishNow()
        analyzer = nil
    }

    private func closeMicrophone() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        audio?.finish()
        audio = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Not main-actor isolated: the system calls the block on its audio thread.
    private nonisolated static func tap(_ converter: AVAudioConverter, _ format: AVAudioFormat,
                                        _ audio: AsyncStream<AnalyzerInput>.Continuation) -> AVAudioNodeTapBlock {
        // Only the audio thread uses it, one buffer at a time.
        nonisolated(unsafe) let converter = converter
        return { buffer, _ in
            let size = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) else { return }
            nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                defer { next = nil }
                status.pointee = next == nil ? .noDataNow : .haveData
                return next
            }
            if error == nil, converted.frameLength > 0 { audio.yield(AnalyzerInput(buffer: converted)) }
        }
    }

    private nonisolated static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }
}
