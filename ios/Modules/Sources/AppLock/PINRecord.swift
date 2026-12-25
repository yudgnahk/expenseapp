import Foundation

/// REVIEW GATE 4. What is kept of the PIN: a salted, slow hash, never the digits. It goes in the Keychain.
struct PINRecord: Codable, Equatable {
    /// (PIN, salt, rounds) -> hash.
    typealias Hash = @Sendable (String, Data, Int) -> Data

    private let salt: Data
    private let hash: Data
    private let rounds: Int
    private(set) var wrongTries = 0
    private var lastWrongAt: Date?

    init(pin: String, hash: Hash) {
        var random = SystemRandomNumberGenerator()
        salt = Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &random) })
        rounds = 100_000
        self.hash = hash(pin, salt, rounds)
    }

    /// Four free mistakes, then longer and longer waits. Counted in the Keychain, so closing the app does not reset it.
    /// Changing the phone's clock skips a wait, but by hand that is far too slow to try a million PINs.
    func waitUntil(now: Date) -> Date? {
        guard let lastWrongAt, lastWrongAt <= now else { return nil }
        let wait: TimeInterval = switch wrongTries {
        case ..<5: 0
        case 5: 30
        case 6: 60
        case 7: 5 * 60
        default: 15 * 60
        }
        let end = lastWrongAt.addingTimeInterval(wait)
        return end > now ? end : nil
    }

    /// Compares, and counts a mistake.
    mutating func matches(_ pin: String, now: Date, hash: Hash) -> Bool {
        guard hash(pin, salt, rounds) == self.hash else {
            wrongTries += 1
            lastWrongAt = now
            return false
        }
        wrongTries = 0
        lastWrongAt = nil
        return true
    }
}
