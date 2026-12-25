import Core
import Foundation

/// Reads what speech recognition writes for a spoken entry: "cà phê ba mươi lăm nghìn", "tiền nhà 5 triệu rưỡi",
/// "ăn trưa 45 nghìn grab 32 nghìn". Amounts may be words or digits, and several entries may have no comma between them.
///
/// Port of backend/internal/parse/spoken.go; both are tested against eval/fixtures/spoken_text.json. Change both together.
/// An amount that people use for two values ("ba hai nghìn", "một trăm hai nghìn") is unclear, never guessed.
public enum SpokenTextParser {
    public struct Item: Equatable, Sendable {
        public var description: String
        public var money: Money
        /// 1 for "hôm qua", 2 for "hôm kia".
        public var daysAgo: Int
    }

    /// Returns nil when any part is unclear; the caller then asks the user.
    public static func parse(_ text: String, defaultCurrency: Currency) -> [Item]? {
        guard var tokens = takeDays(from: tokenize(text)), !tokens.isEmpty, !isNotSpending(tokens) else { return nil }
        tokens[tokens.count - 1].endsClause = true

        let reader = SpokenAmountReader(t: tokens, defaultCurrency: defaultCurrency)
        var clauses: [Clause] = [], waiting: String?, pieces: [Piece] = [], day: Day?, start = 0, i = 0
        while i < tokens.count {
            let next: Int
            switch reader.read(i) {
            case .unclear: return nil
            case .amount(let money, let end):
                pieces.append(.amount(money))
                next = end
            case .words(let end):
                let words = tokens[i..<end].map(\.text).joined(separator: " ")
                if case .text(let before)? = pieces.last {
                    pieces[pieces.count - 1] = .text(before + " " + words)
                } else {
                    pieces.append(.text(words))
                }
                next = end
            }
            if tokens[next - 1].endsClause {
                // A day said with nothing to buy yet belongs to the next clause.
                let days = [day].compactMap { $0 } + tokens[start..<next].compactMap(\.day)
                guard let entries = entries(in: pieces, &waiting), Set(days.map(\.ago)).count <= 1 else { return nil }
                day = days.first
                if !entries.isEmpty {
                    clauses.append(Clause(entries: entries, day: day))
                    day = nil
                }
                (pieces, start) = ([], next)
            }
            i = next
        }
        guard waiting == nil, let days = shareDays(clauses) else { return nil }
        return zip(clauses, days).flatMap { clause, ago in
            clause.entries.map { Item(description: $0.0, money: $0.1, daysAgo: ago) }
        }
    }

    // MARK: - Entries

    private enum Piece { case text(String), amount(Money) }

    /// Pairs each amount in one clause with its description. A clause without an amount waits for the next one.
    private static func entries(in clause: [Piece], _ waiting: inout String?) -> [(String, Money)]? {
        var texts: [String] = [], amounts: [Money] = [], order = ""
        if let text = waiting { (texts, order) = ([text], "t") }
        for piece in clause {
            switch piece {
            case .amount(let money):
                amounts.append(money)
                order += "a"
            case .text(let raw):
                let text = trimFillers(raw)
                if text.isEmpty { continue }
                if order.last == "t" { return nil } // "cà phê, trà sữa 35 nghìn"
                texts.append(text)
                order += "t"
            }
        }
        if amounts.isEmpty {
            waiting = texts.first
            return []
        }
        waiting = nil
        if amounts.count == 1, !texts.isEmpty { return [(texts.joined(separator: " "), amounts[0])] }
        return texts.count == amounts.count ? Array(zip(texts, amounts)) : nil
    }

    static let fillers: Set<String> = ["hết", "mất", "tốn", "giá", "là", "và", "rồi", "nhé", "nha", "ạ"]

    private static func trimFillers(_ text: String) -> String {
        var words = text.split(separator: " ")[...]
        while let first = words.first, fillers.contains(first.lowercased()) { words.removeFirst() }
        while let last = words.last, fillers.contains(last.lowercased()) { words.removeLast() }
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -:–"))
    }

    // MARK: - Tokens

    struct Token {
        var text: String
        var key: String
        var endsClause = false
        var day: Day?
    }

    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        for line in text.precomposedStringWithCanonicalMapping.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
            for raw in line.split(whereSeparator: \.isWhitespace) {
                let word = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",.?!:\"“”"))
                let ends = raw.last == "," || raw.last == "." || raw.last == "?" || raw.last == "!"
                if word.isEmpty {
                    if ends, !tokens.isEmpty { tokens[tokens.count - 1].endsClause = true }
                    continue
                }
                // "35k" and "45.000đ" are read like "35 k" and "45.000 đ".
                let number = word.prefix { $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }
                let rest = word.dropFirst(number.count).lowercased()
                if !number.isEmpty, SpokenAmountReader.scales[rest] != nil || SpokenAmountReader.currencies[rest] != nil {
                    tokens.append(Token(text: String(number), key: String(number)))
                    tokens.append(Token(text: String(word.dropFirst(number.count)), key: rest, endsClause: ends))
                } else {
                    tokens.append(Token(text: word, key: word.lowercased(), endsClause: ends))
                }
            }
            if !tokens.isEmpty { tokens[tokens.count - 1].endsClause = true }
        }
        return tokens
    }
}
