#if os(iOS)
import AVFoundation
import Core
import Foundation
import Observation
import OnDeviceParser
import Speech

/// Spike 4: Vietnamese speech to text. Records to a file, then transcribes it,
/// on the device first and through Apple's servers only when asked.
@MainActor @Observable
public final class SpeechSpike {
    public struct Attempt: Identifiable, Sendable {
        public var id = UUID()
        public var onDevice: Bool
        public var transcript: String
        public var amounts: String
        public var seconds: Double
        public var error: String?
    }

    public private(set) var status: [(String, String)] = []
    public private(set) var isRecording = false
    public private(set) var attempts: [Attempt] = []
    public var useOnDevice = true

    private let locale = Locale(identifier: "vi-VN")
    private let log: SpikeLog
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?

    public init(log: SpikeLog) {
        self.log = log
    }

    /// Sentences to read aloud; each has a written amount the transcript should contain.
    public static let phrases = [
        "cà phê ba mươi lăm nghìn",
        "ăn trưa bốn mươi lăm nghìn, grab ba mươi hai nghìn",
        "đổ xăng tám mươi nghìn",
        "mua giày một triệu hai",
        "tiền nhà năm triệu rưỡi",
        "trà sữa hai lăm k",
        "taxi sân bay hai trăm năm mươi nghìn đồng",
        "mua sách mười hai đô",
    ]

    public func checkSupport() async {
        let speech = await Self.requestSpeechAuthorization()
        let mic = await AVAudioApplication.requestRecordPermission()
        let recognizer = SFSpeechRecognizer(locale: locale)
        let listed = SFSpeechRecognizer.supportedLocales().contains { $0.identifier.replacingOccurrences(of: "_", with: "-") == "vi-VN" }
        var rows: [(String, String)] = [
            ("Speech permission", String(describing: speech)),
            ("Microphone permission", mic ? "granted" : "denied"),
            ("vi-VN in SFSpeechRecognizer.supportedLocales", listed ? "yes" : "no"),
            ("Recognizer available now", recognizer?.isAvailable == true ? "yes" : "no"),
            ("On-device recognition for vi-VN", recognizer?.supportsOnDeviceRecognition == true ? "yes" : "no"),
        ]
        if #available(iOS 26.0, *) {
            let supported = await SpeechTranscriber.supportedLocales
            let installed = await SpeechTranscriber.installedLocales
            let isVietnamese: (Locale) -> Bool = { $0.language.languageCode?.identifier == "vi" }
            rows.append(("SpeechTranscriber (iOS 26+) supports vi", supported.contains(where: isVietnamese) ? "yes" : "no"))
            rows.append(("SpeechTranscriber vi model installed", installed.contains(where: isVietnamese) ? "yes" : "no"))
        }
        status = rows
        try? log.append(SpikeEvent(spike: "speech", fields: Dictionary(rows, uniquingKeysWith: { $1 })))
    }

    public func startRecording() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        let url = FileManager.default.temporaryDirectory.appending(path: "spike-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.record()
        self.recorder = recorder
        fileURL = url
        isRecording = true
    }

    public func stopAndTranscribe() async {
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false)
        guard let url = fileURL else { return }
        await transcribe(url, onDevice: useOnDevice)
    }

    private func transcribe(_ url: URL, onDevice: Bool) async {
        let started = Date()
        var attempt = Attempt(onDevice: onDevice, transcript: "", amounts: "", seconds: 0)
        do {
            guard let recognizer = SFSpeechRecognizer(locale: locale) else { throw SpikeError("no recognizer for vi-VN") }
            let request = SFSpeechURLRecognitionRequest(url: url)
            request.shouldReportPartialResults = false
            request.requiresOnDeviceRecognition = onDevice
            request.addsPunctuation = true
            attempt.transcript = try await withCheckedThrowingContinuation { continuation in
                let once = Once()
                // The recognizer calls back on its queue, the main queue by default.
                recognizer.recognitionTask(with: request) { result, error in
                    if let error {
                        if once.claim() { continuation.resume(throwing: error) }
                    } else if let result, result.isFinal {
                        if once.claim() { continuation.resume(returning: result.bestTranscription.formattedString) }
                    }
                }
            }
            attempt.amounts = AmountParser.findAll(in: attempt.transcript, defaultCurrency: .vnd)
                .map { "\($0.money.minor) \($0.money.currency.code)\($0.explicit ? "" : " (bare)")" }
                .joined(separator: ", ")
        } catch {
            attempt.error = String(describing: error)
        }
        attempt.seconds = Date().timeIntervalSince(started)
        attempts.insert(attempt, at: 0)
        try? log.append(SpikeEvent(spike: "speech", fields: [
            "on_device": onDevice ? "yes" : "no", "transcript": attempt.transcript,
            "amounts": attempt.amounts, "seconds": String(format: "%.1f", attempt.seconds),
            "error": attempt.error ?? "",
        ]))
    }

    /// Not main-actor isolated: the system calls this handler on a background queue.
    nonisolated static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }
}

extension SFSpeechRecognizerAuthorizationStatus: @retroactive CustomStringConvertible {
    public var description: String {
        switch self {
        case .authorized: "granted"
        case .denied: "denied"
        case .restricted: "restricted"
        case .notDetermined: "not asked"
        @unknown default: "unknown"
        }
    }
}
#endif

/// Lets a callback that may fire more than once resume a continuation only once.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

struct SpikeError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}
