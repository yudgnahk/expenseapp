import AutoLog
import Core
import Foundation
import Observation
import OnDeviceParser
import Persistence

/// What the user is saying, from the first tap on the microphone until the entries are saved.
@MainActor
@Observable
final class VoiceLog {
    enum State { case idle, preparing, listening, finishing }
    enum Problem { case noMicrophone, noLanguage, noModel, oldSystem, failed }

    /// The speech model works on short dictation, about a minute.
    private static let longest = Duration.seconds(55)

    private(set) var state = State.idle
    private(set) var problem: Problem?
    private(set) var wasUsed = false
    /// What was heard. The user can correct it.
    var text = ""

    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var timeLimit: Task<Void, Never>?
    @ObservationIgnored private var stopListening: (@MainActor (_ keepLastWords: Bool) async -> Void)?

    /// Nil while something is unclear.
    func items(in currency: Currency) -> [SpokenTextParser.Item]? {
        SpokenTextParser.parse(text, defaultCurrency: currency)
    }

    func start(_ language: Locale) {
        guard state == .idle else { return }
        wasUsed = true
        guard #available(iOS 26, macOS 26, *) else {
            problem = .oldSystem
            return
        }
        (state, problem, text) = (.preparing, nil, "")
        starting = Task {
            let listener = SpeechListener()
            stopListening = { keep in if keep { await listener.stop() } else { await listener.cancel() } }
            do {
                try await listener.start(language) { [weak self] in self?.text = $0 }
                try Task.checkCancellation()
                state = .listening
                timeLimit = Task { [weak self] in
                    try? await Task.sleep(for: Self.longest)
                    if !Task.isCancelled { await self?.stop() }
                }
            } catch {
                await listener.cancel()
                stopListening = nil
                state = .idle
                if !Task.isCancelled { problem = Self.problem(error) }
            }
        }
    }

    /// The microphone goes off at once; the last words may take a moment.
    func stop() async {
        switch state {
        case .idle, .finishing:
            return
        case .preparing:
            starting?.cancel()
        case .listening:
            state = .finishing
            timeLimit?.cancel()
            await stopListening?(true)
            stopListening = nil
            state = .idle
        }
    }

    @available(iOS 26, macOS 26, *)
    private static func problem(_ error: any Error) -> Problem {
        switch error as? SpeechListener.Failure {
        case .noMicrophone: .noMicrophone
        case .noLanguage: .noLanguage
        case .noModel: .noModel
        case nil: .failed
        }
    }
}

extension AppModel {
    /// Returns false when nothing was saved.
    func add(_ spoken: [SpokenTextParser.Item]) async -> Bool {
        do {
            try await store.add(spoken.map { TransactionRecord($0) })
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }
}
