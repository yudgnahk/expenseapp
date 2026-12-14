import Core
import Foundation

/// Finds money amounts in short text ("35k", "1tr2", "$12.50", "1.200.000đ").
///
/// This is a port of backend/internal/parse/amount.go. Both use the same
/// pattern and rules and are tested against the same fixtures in
/// eval/fixtures/. Change both together.
public enum AmountParser {
    public struct Match: Equatable, Sendable {
        public var money: Money
        /// UTF-16 range of the amount in the text it was found in.
        public var range: NSRange
        /// True when the text carried a unit (k, tr…) or a currency.
        /// A bare number like "50" is not explicit: the user may mean 50k.
        public var explicit: Bool
    }

    /// Same pattern as `amountPattern` in amount.go.
    /// Groups: 1 prefix symbol, 2 number, 3 unit word, 4 digits after "tr", 5 currency suffix.
    // swiftlint:disable:next line_length
    static let pattern = #"(?:(nz\$|us\$|a\$|s\$|\$|€|£|¥|₫)\s?)?([0-9]+(?:[.,][0-9]+)*)(?:\s?(nghìn|nghin|ngàn|ngan|triệu|trieu|tr|củ|k)([0-9]{1,3})?)?(?:\s?(đồng|dong|vnđ|vnd|usd|nzd|aud|eur|gbp|sgd|thb|jpy|krw|cny|đ|₫))?"#

    // NSRegularExpression is documented as safe to use from any thread.
    nonisolated(unsafe) static let regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])

    static let prefixCurrency: [String: String] = [
        "$": "USD", "us$": "USD", "nz$": "NZD", "a$": "AUD", "s$": "SGD",
        "€": "EUR", "£": "GBP", "¥": "JPY", "₫": "VND",
    ]

    static let suffixCurrency: [String: String] = [
        "đ": "VND", "₫": "VND", "đồng": "VND", "dong": "VND", "vnđ": "VND", "vnd": "VND",
        "usd": "USD", "nzd": "NZD", "aud": "AUD", "eur": "EUR", "gbp": "GBP",
        "sgd": "SGD", "thb": "THB", "jpy": "JPY", "krw": "KRW", "cny": "CNY",
    ]

    static let unitMultiplier: [String: Int] = [
        "k": 1_000, "nghìn": 1_000, "nghin": 1_000, "ngàn": 1_000, "ngan": 1_000,
        "tr": 1_000_000, "triệu": 1_000_000, "trieu": 1_000_000, "củ": 1_000_000,
    ]

    /// Every amount in `text`, left to right.
    public static func findAll(in text: String, defaultCurrency: Currency) -> [Match] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { resolve($0, in: ns, defaultCurrency: defaultCurrency) }
    }

    /// Parses a string that is exactly one amount, like "35k" or "$12.50".
    public static func parse(_ string: String, defaultCurrency: Currency) -> Money? {
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = findAll(in: s, defaultCurrency: defaultCurrency)
        guard matches.count == 1,
              matches[0].range.location == 0,
              NSMaxRange(matches[0].range) == (s as NSString).length
        else { return nil }
        return matches[0].money
    }

    // MARK: - Matching

    private static func group(_ m: NSTextCheckingResult, _ n: Int, in ns: NSString) -> String {
        let r = m.range(at: n)
        return r.location == NSNotFound ? "" : ns.substring(with: r).lowercased()
    }

    /// If the full match runs into a letter ("35 kem"), retry with fewer trailing parts ("35").
    private static func resolve(_ m: NSTextCheckingResult, in ns: NSString, defaultCurrency: Currency) -> Match? {
        let start = m.range.location
        guard boundaryBefore(ns, start) else { return nil }
        let prefix = group(m, 1, in: ns), number = group(m, 2, in: ns)
        let unit = group(m, 3, in: ns), tail = group(m, 4, in: ns), suffix = group(m, 5, in: ns)

        var candidates: [(end: Int, unit: String, tail: String, suffix: String)] = [
            (NSMaxRange(m.range), unit, tail, suffix),
        ]
        if !suffix.isEmpty {
            var end = NSMaxRange(m.range(at: 2))
            if !unit.isEmpty {
                end = NSMaxRange(m.range(at: tail.isEmpty ? 3 : 4))
            }
            candidates.append((end, unit, tail, ""))
        }
        if !unit.isEmpty {
            candidates.append((NSMaxRange(m.range(at: 2)), "", "", ""))
        }
        for c in candidates where boundaryAfter(ns, c.end) {
            guard let money = build(prefix: prefix, number: number, unit: c.unit, tail: c.tail,
                                    suffix: c.suffix, defaultCurrency: defaultCurrency)
            else { continue }
            return Match(money: money,
                         range: NSRange(location: start, length: c.end - start),
                         explicit: !prefix.isEmpty || !c.unit.isEmpty || !c.suffix.isEmpty)
        }
        return nil
    }

    private static func character(before i: Int, in ns: NSString) -> Character? {
        guard i > 0 else { return nil }
        let r = ns.rangeOfComposedCharacterSequence(at: i - 1)
        return ns.substring(with: r).first
    }

    private static func character(at i: Int, in ns: NSString) -> Character? {
        guard i < ns.length else { return nil }
        let r = ns.rangeOfComposedCharacterSequence(at: i)
        return ns.substring(with: r).first
    }

    private static func boundaryBefore(_ ns: NSString, _ i: Int) -> Bool {
        guard let c = character(before: i, in: ns) else { return true }
        return !c.isLetter && !c.isNumber
    }

    private static func boundaryAfter(_ ns: NSString, _ i: Int) -> Bool {
        guard let c = character(at: i, in: ns) else { return true }
        return !c.isLetter && !c.isNumber && c != "$"
    }

    // MARK: - Value

    static func build(prefix: String, number: String, unit: String, tail: String,
                      suffix: String, defaultCurrency: Currency) -> Money? {
        var code = defaultCurrency.code
        let pc = prefixCurrency[prefix], sc = suffixCurrency[suffix]
        if let pc, let sc, pc != sc { return nil }
        if let pc { code = pc } else if let sc { code = sc }
        guard let currency = Currency(code: code) else { return nil }
        guard let parsed = parseDecimal(number) else { return nil }
        let (mantissa, scale) = parsed

        let mult = unit.isEmpty ? 1 : (unitMultiplier[unit] ?? 1)
        // value = mantissa * mult / 10^scale (+ tail for "1tr2"), in major units.
        // Decimal is base 10 with 38 digits, so this arithmetic is exact.
        var value = mantissa * Decimal(mult)
        if !tail.isEmpty {
            guard mult == 1_000_000, scale == 0, let t = Decimal(string: tail) else {
                return nil // "35k2" or "1.5tr2" make no sense
            }
            value += t * pow(10, 6 - tail.count)
        }
        value = value * pow(10, currency.exponent) / pow(10, scale)

        var rounded = Decimal()
        var input = value
        NSDecimalRound(&rounded, &input, 0, .plain) // half up for positive values
        if rounded != value, unit.isEmpty {
            return nil // "1.5" VND is ambiguous; let the LLM decide
        }
        guard rounded > 0, rounded <= Decimal(Int64.max) else { return nil }
        return Money(minor: NSDecimalNumber(decimal: rounded).int64Value, currency: currency)
    }

    /// Reads "1.200.000", "1,5", "1,234.56" as a mantissa and a decimal scale.
    /// One separator followed by exactly 3 digits is read as a thousands separator.
    static func parseDecimal(_ s: String) -> (Decimal, Int)? {
        let chars = Array(s)
        guard s.filter(\.isNumber).count <= 18 else { return nil }
        let lastDot = chars.lastIndex(of: "."), lastComma = chars.lastIndex(of: ",")
        var decimalSep: Int?
        switch (lastDot, lastComma) {
        case let (d?, c?):
            decimalSep = max(d, c)
        case let (pos?, nil), let (nil, pos?):
            let sep = chars[pos]
            if chars.filter({ $0 == sep }).count == 1, chars.count - pos - 1 != 3 {
                decimalSep = pos
            }
        case (nil, nil):
            break
        }
        var intPart = chars[...], frac = chars[0..<0]
        if let p = decimalSep {
            intPart = chars[..<p]
            frac = chars[(p + 1)...]
            if frac.contains(".") || frac.contains(",") { return nil }
        }
        let groups = intPart.split(whereSeparator: { $0 == "." || $0 == "," })
        for (i, g) in groups.enumerated() where i > 0 && g.count != 3 {
            return nil
        }
        let digits = groups.map { String($0) }.joined() + String(frac)
        guard !digits.isEmpty, let n = Decimal(string: digits) else { return nil }
        return (n, frac.count)
    }
}
