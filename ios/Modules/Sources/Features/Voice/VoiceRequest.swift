import Foundation
import Observation

/// Set by the "speak an expense" action, which opens the app; the root view then opens the voice screen.
@MainActor
@Observable
public final class VoiceRequest {
    public static let shared = VoiceRequest()

    private(set) var isWaiting = false
    @ObservationIgnored private var askedAt = Date.distantPast

    public func ask() {
        askedAt = Date()
        isWaiting = true
    }

    /// True once per request. An old one no longer starts the microphone.
    func take() -> Bool {
        defer { isWaiting = false }
        return isWaiting && -askedAt.timeIntervalSinceNow < 60
    }
}
