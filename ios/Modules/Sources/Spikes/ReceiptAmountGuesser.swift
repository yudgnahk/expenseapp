import Core
import Foundation
import OnDeviceParser

/// Spike 3: picks the amount paid from OCR rows of a receipt or a transfer screenshot.
/// Just enough to measure OCR quality; the real pipeline sends the text to the parser and LLM.
public enum ReceiptAmountGuesser {
    public struct Guess: Sendable, Equatable {
        public var money: Money
        public var row: String
        /// The label that decided it, or "largest" when no label matched.
        public var reason: String
    }

    /// Labels for the amount paid, best first, written without diacritics.
    static let totalLabels = [
        "tong thanh toan", "tong tien thanh toan", "khach phai tra", "can thanh toan",
        "tong cong", "tong tien", "so tien", "thanh toan", "grand total", "total", "amount", "tong",
    ]

    /// Rows with these words hold other amounts: cash handed over, change, balance, tax, fees.
    static let otherLabels = [
        "khach dua", "tien mat", "thoi lai", "tien thua", "tra lai", "so du", "giam gia", "chiet khau",
        "vat", "thue", "phi", "subtotal", "tam tinh", "change", "cash", "balance", "tax", "discount",
    ]

    public static func guess(rows: [String], defaultCurrency: Currency = .vnd) -> Guess? {
        let folded = rows.map(fold)
        var best: (rank: Int, guess: Guess)?
        for (i, row) in folded.enumerated() where !isExcluded(row) {
            guard let rank = totalLabels.firstIndex(where: { contains(word: $0, in: row) }) else { continue }
            var candidates = amounts(in: rows[i], defaultCurrency: defaultCurrency)
            var source = rows[i]
            if candidates.isEmpty, i + 1 < rows.count, !isExcluded(folded[i + 1]) {
                candidates = amounts(in: rows[i + 1], defaultCurrency: defaultCurrency)
                source = rows[i + 1]
            }
            guard let money = candidates.last else { continue }
            if let current = best, current.rank <= rank { continue }
            best = (rank, Guess(money: money, row: source, reason: totalLabels[rank]))
        }
        if let best { return best.guess }

        // No label: the largest amount that looks like money, outside the excluded rows.
        let fallback = rows.enumerated()
            .filter { !isExcluded(folded[$0.offset]) }
            .flatMap { row in amounts(in: row.element, defaultCurrency: defaultCurrency).map { ($0, row.element) } }
            .max { $0.0.minor < $1.0.minor }
        return fallback.map { Guess(money: $0.0, row: $0.1, reason: "largest") }
    }

    /// Amounts that look like money: with a unit or currency, or with thousands grouping ("125.000").
    static func amounts(in row: String, defaultCurrency: Currency) -> [Money] {
        let ns = row as NSString
        return AmountParser.findAll(in: row, defaultCurrency: defaultCurrency).compactMap { match in
            let text = ns.substring(with: match.range)
            let grouped = text.range(of: #"[0-9][.,][0-9]{3}"#, options: .regularExpression) != nil
            return match.explicit || grouped ? match.money : nil
        }
    }

    static func fold(_ s: String) -> String {
        let lower = s.lowercased().replacingOccurrences(of: "đ", with: "d")
        let plain = lower.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let spaced = plain.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return " " + String(spaced).split(separator: " ").joined(separator: " ") + " "
    }

    /// "Tổng cộng (đã gồm VAT)" is still the total: a strong total label beats the other labels.
    static func isExcluded(_ folded: String) -> Bool {
        contains(any: otherLabels, in: folded) && !contains(any: Array(totalLabels.prefix(6)), in: folded)
    }

    static func contains(word: String, in folded: String) -> Bool {
        folded.contains(" \(word) ")
    }

    static func contains(any words: [String], in folded: String) -> Bool {
        words.contains { contains(word: $0, in: folded) }
    }
}
