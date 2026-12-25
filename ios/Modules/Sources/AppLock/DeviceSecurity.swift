#if canImport(Security) && canImport(LocalAuthentication)
import CommonCrypto
import Foundation
import LocalAuthentication
import Security

// REVIEW GATE 4. The parts of the lock that only exist on Apple systems.

extension AppLock {
    /// The lock the app uses.
    public static func standard() -> AppLock {
        AppLock(secrets: KeychainStore(), owner: DeviceOwner(), hash: PBKDF2.hash)
    }
}

enum PBKDF2 {
    static func hash(pin: String, salt: Data, rounds: Int) -> Data {
        var out = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), pin, pin.utf8.count, [UInt8](salt), salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        precondition(status == kCCSuccess, "PBKDF2 only fails on wrong arguments")
        return Data(out)
    }
}

/// One Keychain item, on this iPhone only: not in backups, not in iCloud, readable only while the phone is unlocked.
struct KeychainStore: SecretStore {
    struct Failure: Error { let status: OSStatus }

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app-lock", kSecAttrAccount: "pin"]
    }

    func read() throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return data
    }

    func write(_ data: Data) throws {
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}

struct DeviceOwner: OwnerCheck {
    /// None when the phone has no Face ID or Touch ID set up, or the user refused it to this app.
    var biometry: Biometry {
        let context = LAContext()
        var error: NSError?
        let isReady = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        // Locked out after too many tries: it is still there, and works again after the iPhone's passcode.
        guard isReady || error?.code == LAError.biometryLockout.rawValue else { return .none }
        return switch context.biometryType {
        case .faceID: .faceID
        case .touchID: .touchID
        default: .none
        }
    }

    var hasPasscode: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func confirmWithBiometrics(reason: String) async -> Bool {
        let context = LAContext()
        // No "Enter Password" button: the app's own PIN pad is right behind.
        context.localizedFallbackTitle = ""
        return await confirm(context, .deviceOwnerAuthenticationWithBiometrics, reason)
    }

    func confirmWithPasscode(reason: String) async -> Bool {
        await confirm(LAContext(), .deviceOwnerAuthentication, reason)
    }

    private func confirm(_ context: LAContext, _ policy: LAPolicy, _ reason: String) async -> Bool {
        (try? await context.evaluatePolicy(policy, localizedReason: reason)) ?? false
    }
}
#endif
