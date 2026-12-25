import Foundation
import Testing
@testable import AppLock

/// The rules of the lock, with a fake Keychain and a fake Face ID.
@MainActor @Suite struct AppLockTests {
    private final class FakeKeychain: SecretStore, @unchecked Sendable {
        struct Broken: Error {}
        var data: Data?
        var isReadable = true
        var isWritable = true
        func read() throws -> Data? { if isReadable { data } else { throw Broken() } }
        func write(_ data: Data) throws { if isWritable { self.data = data } else { throw Broken() } }
        func delete() throws { data = nil }
    }

    private final class FakeOwner: OwnerCheck, @unchecked Sendable {
        var biometry = Biometry.faceID
        var hasPasscode = true
        var passes = true
        var asked = 0
        /// Runs while the question is on screen.
        var meanwhile: (@MainActor () -> Void)?
        func confirmWithBiometrics(reason: String) async -> Bool {
            asked += 1
            await meanwhile?()
            return passes
        }
        func confirmWithPasscode(reason: String) async -> Bool {
            await meanwhile?()
            return passes
        }
    }

    private let keychain = FakeKeychain()
    private let owner = FakeOwner()
    private let defaults: UserDefaults
    private let pin = "482915"

    init() throws { defaults = try #require(UserDefaults(suiteName: "lock-tests-" + UUID().uuidString)) }

    /// A launch of the app.
    private func launch() -> AppLock {
        AppLock(secrets: keychain, owner: owner, defaults: defaults) { pin, salt, _ in Data(pin.utf8) + salt }
    }

    private func launchLocked(delay: LockDelay = .immediately, biometrics: Bool = false) async throws -> AppLock {
        let first = launch()
        try first.setPIN(pin)
        first.delay = delay
        if biometrics { await first.setUsesBiometrics(true, reason: "") }
        owner.asked = 0
        return launch()
    }

    @Test func offUntilTheUserTurnsItOn() {
        let lock = launch()
        #expect(!lock.isOn && !lock.isLocked && lock.hasOpened)
        lock.cover()
        lock.leave()
        lock.enter()
        #expect(!lock.hidesApp)
    }

    @Test func turningItOnLocksTheNextLaunchNotThisOne() throws {
        let lock = launch()
        try lock.setPIN(pin)
        #expect(lock.isOn && !lock.isLocked)
        let next = launch()
        #expect(next.isLocked && !next.hasOpened)
        #expect(next.unlock(pin: "000000") == .wrong)
        #expect(next.isLocked && !next.hasOpened)
        #expect(next.unlock(pin: pin) == .right)
        #expect(!next.isLocked && next.hasOpened)
    }

    /// The widgets hide amounts while the lock is on, and are updated where there is no `AppLock`.
    @Test func whetherItIsOnCanBeReadWithoutScreens() throws {
        #expect(!AppLock.isOn(in: defaults))
        let lock = launch()
        try lock.setPIN(pin)
        #expect(AppLock.isOn(in: defaults))
        lock.turnOff()
        #expect(!AppLock.isOn(in: defaults))
    }

    @Test func thePINIsNotKept() throws {
        try launch().setPIN(pin)
        let stored = try #require(keychain.data)
        let other = FakeKeychain()
        try AppLock(secrets: other, owner: owner, defaults: defaults) { pin, salt, _ in Data(pin.utf8) + salt }.setPIN(pin)
        #expect(other.data != stored, "the salt differs each time")
        #expect(defaults.dictionaryRepresentation().values.allSatisfy { "\($0)" != pin })
    }

    @Test func aPINThatCannotBeSavedLeavesTheLockOff() {
        keychain.isWritable = false
        let lock = launch()
        #expect(throws: (any Error).self) { try lock.setPIN(pin) }
        #expect(!lock.isOn && !launch().isLocked)
    }

    @Test func anUnreadablePINNeverOpensTheApp() async throws {
        let lock = try await launchLocked()
        keychain.isReadable = false
        #expect(lock.unlock(pin: pin) == .unavailable)
        #expect(lock.isLocked)
        keychain.isReadable = true
        #expect(lock.unlock(pin: pin) == .right)
    }

    @Test func mistakesMakeTheUserWaitAlsoAfterARestart() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let lock = try await launchLocked()
        for _ in 1...4 { #expect(lock.unlock(pin: "111111", now: start) == .wrong) }
        let end = start.addingTimeInterval(30)
        #expect(lock.unlock(pin: "111111", now: start) == .wait(until: end))
        let next = launch()
        #expect(next.unlock(pin: pin, now: start.addingTimeInterval(29)) == .wait(until: end), "the right PIN waits too")
        #expect(next.isLocked)
        #expect(next.unlock(pin: "111111", now: end) == .wait(until: end.addingTimeInterval(60)))
        #expect(next.unlock(pin: pin, now: end.addingTimeInterval(60)) == .right)
        // Starts from zero again.
        next.leave()
        #expect(next.unlock(pin: "111111", now: end.addingTimeInterval(61)) == .wrong)
    }

    @Test func aMistakeThatCannotBeCountedIsNotATry() async throws {
        let lock = try await launchLocked()
        keychain.isWritable = false
        #expect(lock.unlock(pin: "111111") == .unavailable)
        #expect(lock.unlock(pin: pin) == .right)
    }

    @Test func locksAfterTheChosenTimeAway() async throws {
        let lock = try await launchLocked(delay: .oneMinute)
        #expect(lock.unlock(pin: pin) == .right)
        let left = ContinuousClock.now
        lock.leave(at: left)
        #expect(!lock.isLocked && lock.hidesApp, "covered in the app switcher")
        lock.enter(at: left + .seconds(59))
        lock.uncover()
        #expect(!lock.hidesApp)
        lock.leave(at: left)
        lock.enter(at: left + .seconds(60))
        #expect(lock.isLocked && lock.hasOpened, "what the user was typing stays under the lock screen")
    }

    @Test func locksAtOnceWhenSetTo() async throws {
        let lock = try await launchLocked()
        #expect(lock.unlock(pin: pin) == .right)
        lock.cover()
        #expect(!lock.isLocked, "Control Center does not lock")
        lock.uncover()
        #expect(!lock.hidesApp)
        lock.leave()
        #expect(lock.isLocked)
    }

    @Test func faceIDOpensAndAsksByItselfOnlyOnce() async throws {
        let lock = try await launchLocked(biometrics: true)
        owner.passes = false
        await lock.askByItself(reason: "")
        await lock.askByItself(reason: "")
        #expect(owner.asked == 1 && lock.isLocked)
        owner.passes = true
        await lock.unlockWithBiometrics(reason: "")
        #expect(!lock.isLocked)
        lock.leave()
        lock.enter()
        lock.uncover()
        await lock.askByItself(reason: "")
        #expect(owner.asked == 3 && !lock.isLocked)
    }

    @Test func faceIDDoesNothingUntilTurnedOn() async throws {
        let lock = try await launchLocked()
        await lock.unlockWithBiometrics(reason: "")
        #expect(owner.asked == 0 && lock.isLocked)
    }

    @Test func aFaceIDAnswerFromBeforeLeavingDoesNotOpen() async throws {
        let lock = try await launchLocked(biometrics: true)
        owner.meanwhile = { lock.leave() }
        await lock.unlockWithBiometrics(reason: "")
        #expect(lock.isLocked)
    }

    @Test func thePasscodeScreenMaySendTheAppToTheBackground() async throws {
        let lock = try await launchLocked()
        owner.meanwhile = {
            lock.leave()
            lock.enter()
        }
        #expect(await lock.startReset(reason: ""))
        #expect(lock.isLocked && lock.isResettingPIN)
        try lock.finishReset(pin: "135790")
        #expect(!lock.isLocked)
    }

    @Test func theOwnerCanTurnItOffWhenNoNewPINCanBeSaved() async throws {
        let lock = try await launchLocked()
        lock.turnOffInstead()
        #expect(lock.isLocked && lock.isOn, "not without the passcode")
        #expect(await lock.startReset(reason: ""))
        keychain.isWritable = false
        #expect(throws: FakeKeychain.Broken.self) { try lock.finishReset(pin: "135790") }
        #expect(lock.isLocked)
        lock.turnOffInstead()
        #expect(!lock.hidesApp && lock.hasOpened && !lock.isOn && !lock.isResettingPIN)
        #expect(!launch().isLocked)
    }

    @Test func aForgottenPINIsReplacedWithTheIPhonePasscode() async throws {
        let lock = try await launchLocked()
        try lock.finishReset(pin: "135790")
        #expect(lock.isLocked, "not without the passcode")
        owner.passes = false
        #expect(await lock.startReset(reason: "") == false)
        owner.passes = true
        #expect(await lock.startReset(reason: ""))
        #expect(lock.isLocked)
        lock.leave()
        try lock.finishReset(pin: "135790")
        #expect(lock.isLocked, "leaving the app ends the reset")
        #expect(await lock.startReset(reason: ""))
        try lock.finishReset(pin: "135790")
        #expect(!lock.isLocked)
        #expect(launch().unlock(pin: "135790") == .right)
    }

    @Test func aNewPhoneWithoutThePINAsksForANewOne() async throws {
        let lock = try await launchLocked(biometrics: true)
        keychain.data = nil
        #expect(lock.unlock(pin: pin) == .unavailable)
        await lock.unlockWithBiometrics(reason: "")
        #expect(lock.isLocked && lock.isResettingPIN)
        try lock.finishReset(pin: "135790")
        #expect(!lock.isLocked)
    }

    @Test func turningItOffForgetsThePIN() async throws {
        let lock = try await launchLocked(biometrics: true)
        #expect(lock.unlock(pin: pin) == .right)
        lock.turnOff()
        #expect(keychain.data == nil && !lock.hidesApp && !lock.usesBiometrics)
        #expect(!launch().isLocked)
    }

    #if canImport(CommonCrypto)
    @Test func thePINHashIsPBKDF2() {
        // PBKDF2-HMAC-SHA256 of "password" / "salt" with 1 round, the widely published test vector.
        let hash = PBKDF2.hash(pin: "password", salt: Data("salt".utf8), rounds: 1)
        #expect(hash.map { String(format: "%02x", $0) }.joined() == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
    }
    #endif
}
