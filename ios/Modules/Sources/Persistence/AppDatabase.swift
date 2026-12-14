import Foundation
import GRDB

/// The app's local SQLite database (local-first: the app works fully offline).
public final class AppDatabase: Sendable {
    public let writer: any DatabaseWriter

    public init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// The on-disk database. It lives in the App Group container so the
    /// share extension and App Intents can write to it too.
    public static func makeShared(appGroupID: String?) throws -> AppDatabase {
        let fm = FileManager.default
        let base: URL
        if let appGroupID, let group = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            base = group
        } else {
            base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        }
        let dir = base.appending(path: "Database", directoryHint: .isDirectory)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var config = Configuration()
        config.foreignKeysEnabled = true
        let pool = try DatabasePool(path: dir.appending(path: "app.sqlite").path, configuration: config)
        return try AppDatabase(pool)
    }

    /// A fresh in-memory database, for tests and SwiftUI previews.
    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue())
    }
}
