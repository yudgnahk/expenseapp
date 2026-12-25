import BankNotifications
import Foundation

/// Text found in an image and where it is. Positions go from 0 to 1, from the top left corner.
public struct TextPiece: Sendable, Hashable {
    public var text: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// What a second look at the same place read, when its numbers differ.
    public var secondText: String?

    public init(_ text: String, x: Double, y: Double, width: Double, height: Double, secondText: String? = nil) {
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.secondText = secondText
    }

    var midY: Double { y + height / 2 }

    /// The share of the smaller piece that the other one covers, as long as both are on the same line.
    func overlap(_ other: TextPiece) -> Double {
        guard abs(midY - other.midY) < min(height, other.height) * 0.6 else { return 0 }
        let shared = min(x + width, other.x + other.width) - max(x, other.x)
        return max(0, shared) / max(min(width, other.width), 0.000_1)
    }
}

public enum ImageText {
    /// Joins two readings of one image.
    ///
    /// Developers report that text recognition on iOS 27 drops some lines and misreads some digits on real
    /// iPhones, and that another image width gives other mistakes. So a line that only one reading found is
    /// kept, and a number that the two read differently is marked, for the reader to ask about.
    public static func merge(_ first: [TextPiece], _ second: [TextPiece]) -> [TextPiece] {
        var kept = withoutRepeats(first)
        for piece in withoutRepeats(second) {
            let same = kept.indices.filter { kept[$0].overlap(piece) > 0.5 }.sorted { kept[$0].x < kept[$1].x }
            guard !same.isEmpty else {
                kept.append(piece)
                continue
            }
            let old = numbers(in: same.map { kept[$0].text }.joined(separator: " ")), new = numbers(in: piece.text)
            if new.isEmpty || new == old || old.contains(all: new) { continue }
            if old.isEmpty {
                // The first reading lost the number: take this piece in place of what it covers.
                same.sorted(by: >).forEach { kept.remove(at: $0) }
                kept.append(piece)
            } else if let i = same.first(where: { !numbers(in: kept[$0].text).isEmpty }) {
                kept[i].secondText = piece.text
            }
        }
        return kept
    }

    /// One line may come back whole and also in parts.
    static func withoutRepeats(_ pieces: [TextPiece]) -> [TextPiece] {
        var kept: [TextPiece] = []
        for piece in pieces.sorted(by: { $0.width > $1.width }) {
            let isRepeat = kept.contains {
                $0.overlap(piece) > 0.7 && NotificationText.fold($0.text).contains(NotificationText.fold(piece.text))
            }
            if !isRepeat { kept.append(piece) }
        }
        return kept
    }

    /// Runs of three digits or more, without the marks between them, and short ones with a unit: "35k", "1,5 triệu".
    private static func numbers(in text: String) -> [String] {
        let text = NotificationText(AmountFinder.cleaned(text))
        return text.matches(#"([$€£¥]\s?)?([0-9][0-9.,]*)(?:\s?(k|nghin|ngan|trieu|tr|d|dong|vnd)(?![a-z0-9]))?"#).compactMap { match in
            let digits = text.folded.substring(with: match.range(at: 2)).filter(\.isNumber)
            let hasUnit = match.range(at: 1).location != NSNotFound || match.range(at: 3).location != NSNotFound
            return digits.count >= 3 || hasUnit ? digits : nil
        }
    }

    /// Pieces on the same printed line, top to bottom, so a label and its amount end up together.
    static func rows(_ pieces: [TextPiece]) -> [Row] {
        var rows: [[TextPiece]] = []
        for piece in pieces.sorted(by: { $0.midY < $1.midY }) {
            if let last = rows.last?.last, abs(last.midY - piece.midY) < min(last.height, piece.height) * 0.6 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { Row(pieces: $0.sorted { $0.x < $1.x }) }
    }
}

private extension [String] {
    func contains(all others: [String]) -> Bool { others.allSatisfy(contains) }
}
