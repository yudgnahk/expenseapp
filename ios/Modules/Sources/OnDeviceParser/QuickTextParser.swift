import Core
import Foundation

/// Handles the common short forms ("cà phê 35k", "ăn trưa 45k, grab 32k")
/// on device, with no network. Port of backend/internal/parse/quicktext.go.
public enum QuickTextParser {
    public struct Item: Equatable, Sendable {
        public var description: String
        public var money: Money
    }

    /// A comma needs a space after it, so "1,5tr" stays one amount.
    nonisolated(unsafe) static let separator = try! NSRegularExpression(pattern: #",\s+|;|\n"#)

    /// Returns nil when any item is unclear; the caller should then ask the server.
    public static func parse(_ text: String, defaultCurrency: Currency) -> [Item]? {
        let ns = text as NSString
        var parts: [String] = []
        var cursor = 0
        for m in separator.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            cursor = NSMaxRange(m.range)
        }
        parts.append(ns.substring(from: cursor))

        var items: [Item] = []
        for raw in parts {
            let part = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if part.isEmpty { continue }
            let matches = AmountParser.findAll(in: part, defaultCurrency: defaultCurrency)
            guard matches.count == 1, matches[0].explicit else {
                return nil // no amount, a bare "50", or several numbers
            }
            let p = part as NSString
            let r = matches[0].range
            if halfFollows(p.substring(from: NSMaxRange(r))) {
                return nil // "2 củ rưỡi" is 2.5 million, not 2
            }
            let rest = p.substring(to: r.location) + " " + p.substring(from: NSMaxRange(r))
            let desc = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " -:–"))
            guard !desc.isEmpty else { return nil }
            items.append(Item(description: desc, money: matches[0].money))
        }
        return items.isEmpty ? nil : items
    }

    /// Words that add half a unit to the amount before them ("6 triệu rưỡi").
    static let halfWords: Set<String> = ["rưỡi", "rưởi", "ruoi"]

    static func halfFollows(_ rest: String) -> Bool {
        guard let word = rest.split(whereSeparator: \.isWhitespace).first else { return false }
        return halfWords.contains(word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.;:")))
    }
}
