#if canImport(Security)
import Foundation
import Security

extension SnapshotStore {
    /// The places this app and its widget have, as signed. Works the same in both processes.
    ///
    /// Two of them, because nobody documents what a free Apple ID and Sideloadly leave: the App Group first, then the
    /// Keychain.
    public static func standard(bundle: Bundle = .main) -> SnapshotStore {
        SnapshotStore(places: [groupFile(bundle), SharedKeychainItem()].compactMap { $0 })
    }

    private static func groupFile(_ bundle: Bundle) -> (any SharedPlace)? {
        guard let id = bundle.object(forInfoDictionaryKey: "WidgetGroupID") as? String, !id.isEmpty else { return nil }
        let profile = bundle.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        let names = [id] + (profile.map { SigningProfile.appGroups(in: $0, startingWith: id) } ?? [])
        return names.lazy
            .compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
            .first.map(GroupFile.init)
    }

    /// For the developer section in Settings: which places this copy of the app can write to and read back.
    public var workingPlaces: String {
        let names = places.map { place in
            let works = ((try? place.read()) ?? nil) != nil
            return "\(place is GroupFile ? "App Group" : "Keychain") \(works ? "OK" : "failed")"
        }
        return names.joined(separator: ", ")
    }
}

/// A Keychain item with no access group named. iOS keeps it in the first group the signature gives and looks for it in
/// all of them, so the widget finds it when the two share a group.
///
/// Readable after the first unlock, on this iPhone only: not in backups, not in iCloud.
struct SharedKeychainItem: SharedPlace {
    struct Failure: Error { let status: OSStatus }

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "widget", kSecAttrAccount: "snapshot"]
    }

    func read() throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return data
    }

    func write(_ data: Data) throws {
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
#endif
