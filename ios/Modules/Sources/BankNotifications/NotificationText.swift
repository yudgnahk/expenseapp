import Core
import Foundation
import OnDeviceParser

/// Finds amounts, dates and card digits in a notification.
///
/// Patterns run on `folded`: lower case with Vietnamese marks removed, because banks write both
/// "Hạn thanh toán" and "Han thanh toan". `folded` and `original` have the same UTF-16 length,
/// so a range found in one is valid in the other.
struct NotificationText {
    let original: NSString
    let folded: NSString

    init(_ text: String) {
        let nfc = text.precomposedStringWithCanonicalMapping
        original = nfc as NSString
        folded = Self.fold(nfc) as NSString
    }

    static func fold(_ text: String) -> String {
        var out = ""
        for c in text {
            var f = c.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            if f == "đ" { f = "d" }
            out += f.utf16.count == String(c).utf16.count ? f : String(c)
        }
        return out
    }

    var all: NSRange { NSRange(location: 0, length: folded.length) }

    func matches(_ pattern: String, in range: NSRange? = nil) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            assertionFailure("bad pattern: \(pattern)")
            return []
        }
        // Transparent bounds let a lookbehind see the text before `range`.
        return regex.matches(in: folded as String, options: .withTransparentBounds, range: range ?? all)
    }

    func first(_ pattern: String, in range: NSRange? = nil) -> NSRange? {
        matches(pattern, in: range).first?.range
    }

    func has(_ pattern: String) -> Bool { first(pattern) != nil }

    // MARK: - Amounts

    struct Amount: Equatable {
        var money: Money
        var range: NSRange
        /// "-" for money out, "+" for money in, nil when the text has no sign.
        var sign: Character?
        /// The bank calls it a balance, a limit or a fee, so it is not what was spent.
        var isSideFigure: Bool
    }

    private static let codes = "vnd|usd|nzd|aud|eur|gbp|sgd|thb|jpy|krw|cny"
    private static let amountPattern =
        #"(?<![a-z0-9.,])([+\-−]\s?)?(?:(\#(codes)|\$|€|£|¥|₫)\s?)?([+\-−]\s?)?"#
        + #"([0-9]+(?:[.,][0-9]+)*)(?:\s?(\#(codes)|dong|d|₫)(?![a-z0-9]))?(?![0-9%])"#

    /// Every amount that carries a currency, or a sign and thousands groups ("-45,000").
    /// Bare numbers are left out: they are dates, references and card digits.
    func amounts(defaultCurrency: Currency = .vnd) -> [Amount] {
        matches(Self.amountPattern).compactMap { m in
            func group(_ n: Int) -> String? {
                let r = m.range(at: n)
                return r.location == NSNotFound ? nil : folded.substring(with: r).trimmingCharacters(in: .whitespaces)
            }
            let number = group(4) ?? ""
            let prefix = group(2), suffix = group(5), sign = group(1) ?? group(3)
            let isGrouped = number.range(of: #"^[0-9]{1,3}([.,][0-9]{3})+$"#, options: .regularExpression) != nil
            guard prefix != nil || suffix != nil || (sign != nil && isGrouped) else { return nil }

            let isSymbol = prefix.map { "$€£¥₫".contains($0) } ?? false
            let unit = suffix == "d" ? "đ" : suffix
            let text = (isSymbol ? prefix ?? "" : "") + number + (isSymbol ? "" : " " + (prefix ?? unit ?? ""))
            let money: Money
            if number.allSatisfy({ "0.,".contains($0) }) {
                money = Money(minor: 0, currency: prefix.flatMap { Currency(code: $0) } ?? defaultCurrency)
            } else if let parsed = AmountParser.parse(text, defaultCurrency: defaultCurrency) {
                money = parsed
            } else {
                return nil
            }
            let before = folded.substring(to: m.range.location)
            let side = before.range(of: Vocabulary.sideFigureBefore, options: .regularExpression) != nil
            return Amount(money: money, range: m.range, sign: sign.map { $0 == "+" ? "+" : "-" }, isSideFigure: side)
        }
    }

    // MARK: - Dates

    /// Days written day first, as banks in Vietnam do ("05-01-2027", "5/1", "5 Jan 2027", "2027-01-05").
    /// A missing year is the one that puts the day closest to `reference`.
    func days(in range: NSRange? = nil, reference: CalendarDay) -> [(day: CalendarDay, range: NSRange)] {
        let months = "jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec"
        let pattern = #"(?<![0-9])(?:(20[0-9]{2})-([0-9]{1,2})-([0-9]{1,2})"#
            + #"|([0-9]{1,2})\s?[/\-.]\s?([0-9]{1,2})(?:\s?[/\-.]\s?(20[0-9]{2}|[0-9]{2}))?"#
            + #"|([0-9]{1,2})[ \-](\#(months))[a-z]*\.?,?[ \-]?(20[0-9]{2})?"#
            + #"|([0-9]{1,2}) (?:thang|thg) ([0-9]{1,2})(?:,? (?:nam )?(20[0-9]{2}))?)(?![0-9])"#
        return matches(pattern, in: range).compactMap { m in
            func int(_ n: Int) -> Int? {
                let r = m.range(at: n)
                return r.location == NSNotFound ? nil : Int(folded.substring(with: r))
            }
            let made: CalendarDay?
            if let y = int(1), let mo = int(2), let d = int(3) {
                made = CalendarDay(year: y, month: mo, day: d)
            } else if let d = int(4), let mo = int(5) {
                made = Self.day(d, mo, int(6), near: reference)
            } else if let d = int(7), m.range(at: 8).location != NSNotFound {
                let name = folded.substring(with: m.range(at: 8))
                let mo = (months.components(separatedBy: "|").firstIndex(of: name) ?? 0) + 1
                made = Self.day(d, mo, int(9), near: reference)
            } else if let d = int(10), let mo = int(11) {
                made = Self.day(d, mo, int(12), near: reference)
            } else {
                made = nil
            }
            return made.map { ($0, m.range) }
        }
    }

    private static func day(_ d: Int, _ m: Int, _ year: Int?, near reference: CalendarDay) -> CalendarDay? {
        if let year { return CalendarDay(year: year < 100 ? 2000 + year : year, month: m, day: d) }
        return (-1...1)
            .compactMap { CalendarDay(year: reference.year + $0, month: m, day: d) }
            .min { abs($0.days(since: reference)) < abs($1.days(since: reference)) }
    }

    // MARK: - Card digits

    /// The last four digits of the card or account, when the bank shows them.
    func last4() -> String? {
        let masked = #"[x*•#]\s?-?([0-9]{4})(?![0-9])"#
        // "the" is also English, so the plain Vietnamese "the 1234" needs another Vietnamese word nearby.
        let card = original.range(of: "thẻ", options: .caseInsensitive).location != NSNotFound || has(Vocabulary.plainVietnamese)
            ? "the|card" : "card"
        let labelled = #"\b(?:\#(card)|ending(?: in| with)?|so cuoi|duoi)\b[a-z :]{0,30}([0-9]{4})(?![0-9]|[/\-.,][0-9])"#
        for pattern in [masked, labelled] {
            if let m = matches(pattern).first { return folded.substring(with: m.range(at: 1)) }
        }
        return nil
    }
}
