import Foundation
import Observation

/// Where the PIN's hash is kept: the Keychain in the app, memory in tests.
public protocol SecretStore: Sendable {
    /// Nil when nothing is stored. Throws when that can't be known.
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() throws
}

public enum Biometry: Sendable { case none, faceID, touchID }

/// iOS's own checks that the phone's owner is here.
public protocol OwnerCheck: Sendable {
    var biometry: Biometry { get }
    /// False when the iPhone has no passcode.
    var hasPasscode: Bool { get }
    func confirmWithBiometrics(reason: String) async -> Bool
    /// Asks for the iPhone's passcode (iOS may try Face ID first).
    func confirmWithPasscode(reason: String) async -> Bool
}

/// How long the app may be away before it locks.
public enum LockDelay: Int, CaseIterable, Sendable {
    case immediately = 0, oneMinute = 60, fiveMinutes = 300
}

/// REVIEW GATE 4. The optional app lock: Face ID, with a PIN of the app's own when that fails.
///
/// It hides the screens from someone holding the unlocked phone. It does not encrypt the database, which iOS protects
/// with the iPhone's passcode, and it never stops the Shortcuts actions, which don't go through a screen.
///
/// When the PIN can't be read the app stays locked: an error never opens it.
@MainActor
@Observable
public final class AppLock {
    public enum Answer: Equatable, Sendable {
        case right, wrong
        case wait(until: Date)
        /// The PIN can't be read, or this phone has none (a backup restored on a new iPhone does not bring it).
        case unavailable
    }

    public nonisolated static let pinLength = 6

    public private(set) var isOn: Bool
    public private(set) var isLocked: Bool
    /// True while iOS shows the app from outside, as in the app switcher.
    public private(set) var isCovered = false
    /// False until the first unlock after launch. The screens are not even made before that.
    public private(set) var hasOpened: Bool
    /// The owner proved themselves another way and must now choose a new PIN. Still locked.
    public private(set) var isResettingPIN = false
    public private(set) var usesBiometrics: Bool
    public var delay: LockDelay {
        didSet { defaults.set(delay.rawValue, forKey: Key.delay) }
    }

    /// The lock screen, or a plain cover, is over everything.
    public var hidesApp: Bool { isLocked || isCovered }
    public var biometry: Biometry { owner.biometry }
    /// Without an iPhone passcode there is no way to prove who forgot the PIN.
    public var canReset: Bool { owner.hasPasscode }

    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let owner: any OwnerCheck
    @ObservationIgnored private let hash: @Sendable (String, Data, Int) -> Data
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var leftAt: ContinuousClock.Instant?
    /// Goes up each time the app is left, so an answer to an older question can't open it.
    @ObservationIgnored private var visit = 0
    @ObservationIgnored private var hasAskedByItself = false

    /// Settings only; the PIN itself is never here.
    private enum Key {
        static let isOn = "lock.isOn", biometrics = "lock.biometrics", delay = "lock.delay"
    }

    /// For code with no screens, such as a Shortcuts action that updates the widgets.
    public nonisolated static func isOn(in defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: Key.isOn) }

    public init(secrets: any SecretStore, owner: any OwnerCheck, defaults: UserDefaults = .standard,
                hash: @escaping @Sendable (_ pin: String, _ salt: Data, _ rounds: Int) -> Data) {
        self.secrets = secrets
        self.owner = owner
        self.defaults = defaults
        self.hash = hash
        let isOn = defaults.bool(forKey: Key.isOn)
        self.isOn = isOn
        isLocked = isOn
        hasOpened = !isOn
        usesBiometrics = defaults.bool(forKey: Key.biometrics)
        delay = LockDelay(rawValue: defaults.integer(forKey: Key.delay)) ?? .immediately
    }

    // MARK: - Unlocking

    public func unlock(pin: String, now: Date = Date()) -> Answer {
        let answer = check(pin: pin, now: now)
        if answer == .right { open() }
        return answer
    }

    /// Asks for Face ID when the lock screen appears: once, so a refusal leaves the user with the PIN.
    public func askByItself(reason: String) async {
        guard isLocked, !isCovered, !isResettingPIN, !hasAskedByItself else { return }
        hasAskedByItself = true
        await unlockWithBiometrics(reason: reason)
    }

    public func unlockWithBiometrics(reason: String) async {
        guard isLocked, usesBiometrics else { return }
        let asked = visit
        guard await owner.confirmWithBiometrics(reason: reason), asked == visit, isLocked else { return }
        if hasPIN == false { isResettingPIN = true } else { open() }
    }

    /// "Forgot PIN": the iPhone's passcode allows a new one.
    public func startReset(reason: String) async -> Bool {
        // Counts even if the app went to the background meanwhile: iOS may do that itself for its passcode screen,
        // and then the owner could never get in.
        guard isLocked, await owner.confirmWithPasscode(reason: reason), isLocked else { return false }
        isResettingPIN = true
        return true
    }

    public func finishReset(pin: String) throws {
        guard isResettingPIN else { return }
        try save(pin: pin)
        open()
    }

    /// The way out when the owner proved themselves but the Keychain won't keep a new PIN.
    public func turnOffInstead() {
        guard isResettingPIN else { return }
        turnOff()
        open()
    }

    private func open() {
        isLocked = false
        isResettingPIN = false
        hasOpened = true
    }

    // MARK: - Settings. The screens ask for the current PIN before changing or removing it.

    public func check(pin: String, now: Date = Date()) -> Answer {
        guard let data = try? secrets.read(), var record = try? JSONDecoder().decode(PINRecord.self, from: data) else {
            return .unavailable
        }
        if let end = record.waitUntil(now: now) { return .wait(until: end) }
        let before = record
        let isRight = record.matches(pin, now: now, hash: hash)
        if record != before {
            do {
                try secrets.write(JSONEncoder().encode(record))
            } catch where !isRight {
                // A mistake that can't be counted would give endless tries.
                return .unavailable
            } catch {}
        }
        if isRight { return .right }
        return record.waitUntil(now: now).map { .wait(until: $0) } ?? .wrong
    }

    public func confirmWithPasscode(reason: String) async -> Bool { await owner.confirmWithPasscode(reason: reason) }

    /// Turns the lock on, or changes the PIN. Nothing changes when the PIN can't be saved.
    public func setPIN(_ pin: String) throws {
        try save(pin: pin)
        defaults.set(true, forKey: Key.isOn)
        isOn = true
    }

    public func turnOff() {
        defaults.set(false, forKey: Key.isOn)
        defaults.set(false, forKey: Key.biometrics)
        isOn = false
        usesBiometrics = false
        isLocked = false
        isCovered = false
        // Best effort: without the setting above, a PIN left behind does nothing.
        try? secrets.delete()
    }

    /// Asks once before turning Face ID on, so iOS shows its permission question here and not on the lock screen.
    public func setUsesBiometrics(_ uses: Bool, reason: String) async {
        if uses { guard await owner.confirmWithBiometrics(reason: reason) else { return } }
        usesBiometrics = uses
        defaults.set(uses, forKey: Key.biometrics)
    }

    /// Nil when it can't be known.
    private var hasPIN: Bool? {
        do { return try secrets.read() != nil } catch { return nil }
    }

    private func save(pin: String) throws {
        let data = try JSONEncoder().encode(PINRecord(pin: pin, hash: hash))
        try secrets.write(data)
        // A lock whose PIN did not stick would shut the user out.
        guard try secrets.read() == data else { throw CocoaError(.fileWriteUnknown) }
    }

    // MARK: - Coming and going, told by the scene

    /// The app is about to stop being in front: the app switcher, a call, Control Center, Face ID itself.
    public func cover() { isCovered = isOn }

    public func uncover() { isCovered = false }

    /// The app went to the background.
    public func leave(at now: ContinuousClock.Instant = .now) {
        guard isOn else { return }
        isCovered = true
        visit += 1
        isResettingPIN = false
        hasAskedByItself = false
        leftAt = leftAt ?? now
        if delay == .immediately { isLocked = true }
    }

    /// The app is coming back. Uses a clock that runs while the phone sleeps and that Settings can't change.
    public func enter(at now: ContinuousClock.Instant = .now) {
        if isOn, let leftAt, now - leftAt >= .seconds(delay.rawValue) { isLocked = true }
        leftAt = nil
    }
}
