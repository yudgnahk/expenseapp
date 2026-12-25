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

    /// When it was asked, once per request.
    func take() -> Date? {
        defer { isWaiting = false }
        return isWaiting && Self.isFresh(askedAt) ? askedAt : nil
    }

    /// An old request no longer starts the microphone.
    static func isFresh(_ askedAt: Date) -> Bool { -askedAt.timeIntervalSinceNow < 60 }
}
