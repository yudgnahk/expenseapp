import Foundation
import GRDB
import Synchronization

/// The app's local SQLite database (local-first: the app works fully offline).
public final class AppDatabase: Sendable {
    public let writer: any DatabaseWriter

    public init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    private static let opened = Mutex<[URL: AppDatabase]>([:])

    /// The on-disk database. It lives in the App Group container so the
    /// share extension and App Intents can write to it too.
    ///
    /// One per process: App Intents run inside the app, and GRDB only tells observers about writes
    /// made through their own connection pool. With a second pool the open screens would miss
    /// everything an intent logs.
    public static func makeShared(appGroupID: String?) throws -> AppDatabase {
        try shared(directory: sharedDirectory(appGroupID: appGroupID))
    }

    static func shared(directory: URL) throws -> AppDatabase {
        try opened.withLock { opened in
            if let database = opened[directory.standardizedFileURL] { return database }
            let database = try openShared(directory: directory)
            opened[directory.standardizedFileURL] = database
            return database
        }
    }

    /// The folder that holds the database and other files shared by the app,
    /// its widgets and its App Intents: the App Group container when there is one.
    public static func sharedDirectory(appGroupID: String?) throws -> URL {
        let fm = FileManager.default
        if let appGroupID, let group = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return group
        }
        return try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    /// Opens `directory/Database/app.sqlite`, safe to call from several processes at once
    /// (the app, an App Intent and a widget can all start together).
    ///
    /// Two rules came out of spike 6 (see docs/spikes/week1.md):
    /// - Opening and migrating happen under an exclusive file lock. GRDB reads the applied
    ///   migrations before it starts a transaction, so two processes opening a fresh or
    ///   outdated database at once could both run the same migration, and one would fail.
    /// - Writers wait for each other (busy timeout) instead of failing with SQLITE_BUSY,
    ///   because each process has its own connection pool and they share one WAL file.
    public static func openShared(directory: URL, busyTimeout: TimeInterval = 5) throws -> AppDatabase {
        let fm = FileManager.default
        let dir = directory.appending(path: "Database", directoryHint: .isDirectory)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var config = Configuration()
        config.foreignKeysEnabled = true
        config.busyMode = .timeout(busyTimeout)

        return try withFileLock(at: dir.appending(path: "open.lock")) {
            let pool = try DatabasePool(path: dir.appending(path: "app.sqlite").path, configuration: config)
            return try AppDatabase(pool)
        }
    }

    /// A fresh in-memory database, for tests and SwiftUI previews.
    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue())
    }

    /// Runs `body` while holding an exclusive flock(2) on `url`. The lock is per open file,
    /// so it also orders two openers inside one process (as the tests do).
    static func withFileLock<T>(at url: URL, _ body: () throws -> T) throws -> T {
        let fd = open(url.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            guard errno == EINTR else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}
