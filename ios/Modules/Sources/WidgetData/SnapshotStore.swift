import Foundation

/// Somewhere both the app and its widget extension can reach.
public protocol SharedPlace: Sendable {
    /// Nil when nothing is there.
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() throws
}

/// Hands the snapshot from the app to the widgets.
///
/// The app writes to every place it has; the widget reads the first that answers. The database is not one of these
/// places and never moves for the widgets.
public struct SnapshotStore: Sendable {
    let places: [any SharedPlace]

    public init(places: [any SharedPlace]) { self.places = places }

    public func load() -> SpendingSnapshot? {
        for place in places {
            if let data = try? place.read(), let snapshot = try? JSONDecoder().decode(SpendingSnapshot.self, from: data) {
                return snapshot
            }
        }
        return nil
    }

    /// Returns true when a place changed, so widgets are only redrawn for something new.
    @discardableResult
    public func save(_ snapshot: SpendingSnapshot) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(snapshot) else { return false }
        var changed = false
        for place in places where (try? place.read()) != data {
            do {
                try place.write(data)
                changed = true
            } catch {
                // Old amounts must not stay where the user has just hidden them, nor on a widget drawn from them.
                let hadData = ((try? place.read()) ?? nil) != nil
                if hadData, (try? place.delete()) != nil { changed = true }
            }
        }
        return changed
    }
}

/// A file in the App Group container.
public struct GroupFile: SharedPlace {
    let url: URL

    public init(directory: URL) { url = directory.appending(path: "widget-snapshot.json") }

    public func read() throws -> Data? {
        FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
    }

    public func write(_ data: Data) throws {
        #if os(iOS)
        // Widgets on the Lock Screen and actions from Shortcuts need it while the phone is locked.
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    public func delete() throws { try FileManager.default.removeItem(at: url) }
}

/// The App Groups a signed app really has.
public enum SigningProfile {
    /// Tools that sign with a free Apple ID may rename the group, for example by adding the team id at the end. The profile
    /// they put in the app says the real name.
    public static func appGroups(in profile: Data, startingWith id: String) -> [String] {
        // The profile is a signed envelope around a plain property list.
        guard !id.isEmpty, let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: Data(profile[start.lowerBound..<end.upperBound]), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups.filter { $0 == id || $0.hasPrefix(id + ".") }.sorted()
    }
}
