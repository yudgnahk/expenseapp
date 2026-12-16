import Foundation

/// Week 1 spikes: throwaway code that answers the questions in docs/spikes/week1.md.
/// It is linked into Debug builds only and is deleted once the 1.0 scope is set.
/// Screens here are developer tools, so their text is English and not in a String Catalog.

/// One thing a spike observed, e.g. an Apple Pay automation run with its raw inputs.
public struct SpikeEvent: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var at: Date
    /// notification, applepay, ocr, speech, database
    public var spike: String
    /// Raw values exactly as the system passed them, plus what the spike made of them.
    public var fields: [String: String]

    public init(spike: String, fields: [String: String], at: Date = Date()) {
        self.id = UUID()
        self.at = at
        self.spike = spike
        self.fields = fields
    }
}

/// An append-only JSON-lines file in the shared App Group folder, so the app can show
/// what an intent did while it ran in the background.
public struct SpikeLog: Sendable {
    public let fileURL: URL

    public init(directory: URL) {
        fileURL = directory.appending(path: "Spikes", directoryHint: .isDirectory)
            .appending(path: "events.jsonl")
    }

    /// Appends one line with a single O_APPEND write, so two processes can't interleave lines.
    public func append(_ event: SpikeEvent) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(event)
        data.append(0x0A)
        let fd = open(fileURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        guard written == data.count else { throw POSIXError(.EIO) }
    }

    /// Newest first. Lines that fail to decode are skipped.
    public func events(spike: String? = nil) -> [SpikeEvent] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return data.split(separator: 0x0A)
            .compactMap { try? decoder.decode(SpikeEvent.self, from: Data($0)) }
            .filter { spike == nil || $0.spike == spike }
            .reversed()
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    /// Plain text of every event, oldest first, to paste into the results doc.
    public func report() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return events().reversed().map { event in
            let fields = event.fields.keys.sorted().map { "  \($0): \(event.fields[$0] ?? "")" }
            return (["[\(event.spike)] \(formatter.string(from: event.at))"] + fields).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
