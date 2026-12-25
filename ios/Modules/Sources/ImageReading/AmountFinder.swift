import BankNotifications
import Core
import Foundation
import OnDeviceParser

/// One line of the image, cleaned up, with the amounts in it.
struct Row {
    struct Amount: Equatable {
        var money: Money
        var range: NSRange
        /// "-" for money out, "+" for money in, nil when there is no sign.
        var sign: Character?
        /// A plain number with no currency and no thousands groups. Money only next to a word that says so.
        var isBare: Bool
        /// The two readings of the image disagree here; this is the other value.
        var second: Money?
    }

    var text: NotificationText
    var secondText: NotificationText?
    var midY: Double
    /// The tallest piece: the amount paid is often the biggest thing on the screen.
    var height: Double
    var amounts: [Amount] = []

    init(pieces: [TextPiece]) {
        func joined(_ text: (TextPiece) -> String) -> NotificationText {
            NotificationText(AmountFinder.cleaned(pieces.map(text).joined(separator: "  ")))
        }
        text = joined(\.text)
        secondText = pieces.contains { $0.secondText != nil } ? joined { $0.secondText ?? $0.text } : nil
        midY = pieces.first?.midY ?? 0
        height = pieces.map(\.height).max() ?? 0
    }

    var folded: String { text.folded as String }

    /// The words of the row without its amounts, dates and times.
    func words(without extra: [NSRange] = []) -> String {
        let out = NSMutableString(string: text.original as String)
        for range in (amounts.filter { !$0.isBare }.map(\.range) + extra) {
            out.replaceCharacters(in: range, with: String(repeating: " ", count: range.length))
        }
        return (out as String).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–−+:·•|,.;>"))
    }
}

/// Finds money in the lines of an image. Receipts print amounts with no currency ("75.000"), and text
/// recognition mixes up look-alike characters, so this differs from the reader for notifications.
struct AmountFinder {
    /// For numbers with no currency beside them.
    var currency: Currency
    var defaultCurrency: Currency

    init(_ rows: [Row], defaultCurrency: Currency) {
        self.defaultCurrency = defaultCurrency
        let all = NotificationText(rows.map(\.folded).joined(separator: "\n"))
        let hasDong = all.has(#"[0-9]\s?(?:vnd|dong|d|₫)(?![a-z0-9])|(?<![a-z])vnd(?![a-z])"#)
        let foreign = ["$": "", "usd": "USD", "nzd": "NZD", "aud": "AUD", "eur": "EUR", "€": "EUR", "£": "GBP", "gbp": "GBP",
                       "thb": "THB", "sgd": "SGD", "jpy": "JPY", "¥": "JPY", "krw": "KRW", "cny": "CNY"]
            .filter { all.has(#"(?<![a-z])"# + NSRegularExpression.escapedPattern(for: $0.key) + #"(?![a-z])"#) }
        let codes = Set(foreign.values.map { $0.isEmpty ? Self.dollar(defaultCurrency).code : $0 })
        currency = !hasDong && codes.count == 1 ? codes.first.flatMap { Currency(code: $0) } ?? defaultCurrency : defaultCurrency
    }

    /// "$" is the user's own dollar when they have one.
    private static func dollar(_ own: Currency) -> Currency {
        ["USD", "NZD", "AUD", "SGD"].contains(own.code) ? own : Currency(code: "USD") ?? own
    }

    // MARK: - Characters that look alike

    /// "185.OOO", "l25.000", "185. 000" and "1 250 000 đ" as they were printed.
    static func cleaned(_ text: String) -> String {
        var out = text.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "Ð", with: "Đ").replacingOccurrences(of: "ð", with: "đ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        let look = "OoОоQlI|"
        for range in ranges(#"(?<![\p{L}0-9])(?=[0-9OoОоQlI|]*[.,])(?=[^\s]*[0-9])[0-9OoОоQlI|]+(?:[.,][0-9OoОоQlI|]{2,3})+(?![\p{L}0-9])"#, in: out) {
            let token = (out as NSString).substring(with: range)
            guard token.contains(where: look.contains) else { continue }
            let fixed = String(token.map { "OoОоQ".contains($0) ? "0" : "lI|".contains($0) ? "1" : $0 })
            out = (out as NSString).replacingCharacters(in: range, with: fixed)
        }
        out = out.replacingOccurrences(of: #"(?<=[0-9][.,]) (?=[0-9]{3}(?![0-9.,]))"#, with: "", options: .regularExpression)
        let spaced = #"(?<![0-9.,])[0-9]{1,3}(?: [0-9]{3}){1,3}(?=\s?(?:VND|VNĐ|vnđ|đ|₫|đồng)(?![\p{L}0-9]))"#
        for range in ranges(spaced, in: out) {
            let number = (out as NSString).substring(with: range).replacingOccurrences(of: " ", with: ".")
            out = (out as NSString).replacingCharacters(in: range, with: number)
        }
        return out
    }

    private static func ranges(_ pattern: String, in text: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            assertionFailure("bad pattern: \(pattern)")
            return []
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    // MARK: - Amounts

    private static let codes = "vnd|usd|nzd|aud|eur|gbp|sgd|thb|jpy|krw|cny"
    /// Groups: 1 and 3 sign, 2 currency before, 4 number, 5 unit (k, triệu), 6 currency after.
    private static let pattern = #"(?<![a-z0-9.,/:*#])([+\-−–]\s?)?(?:(\#(codes)|nz\$|us\$|a\$|s\$|\$|€|£|¥|₫)\s?)?([+\-−–]\s?)?"#
        + #"([0-9]+(?:[.,][0-9]+)*)(?:\s?(k|nghin|ngan|trieu|tr)(?![a-z0-9]))?(?:\s?(\#(codes)|dong|d|₫)(?![a-z0-9]))?"#
        + #"(?![0-9%a-z]|\s?%|[/:.,\-][0-9])"#
    /// Codes, phone and account numbers can look like "123.456.789".
    private static let notMoney = #"\b(?:hotline|tel|phone|sdt|dien thoai|mst|ma so thue|stk|(?:so )?(?:tk|tai khoan)|account(?: number| no)?|ref|trace"#
        + #"|(?:ma|so) (?:gd|giao dich|tham chieu|hoa don|hd|don(?: hang)?|the))\b[^0-9\n]{0,14}[0-9][0-9 .\-]{3,}"#

    func amounts(in row: Row) -> [Row.Amount] {
        let first = amounts(in: row.text)
        guard let second = row.secondText.map(amounts), second.map(\.money) != first.map(\.money) else { return first }
        // The same place in both, or the only other number there is.
        return first.enumerated().map { index, amount in
            var amount = amount
            if index < second.count, second.count == first.count, second[index].money != amount.money {
                amount.second = second[index].money
            } else if second.count != first.count {
                amount.second = second.first { $0.money != amount.money }?.money
            }
            return amount
        }
    }

    private func amounts(in text: NotificationText) -> [Row.Amount] {
        let masked = NSMutableString(string: text.folded as String)
        for range in text.matches(Self.notMoney).map(\.range) + DateFinder.dates(in: text).map(\.range) + DateFinder.times(in: text).map(\.range) {
            masked.replaceCharacters(in: range, with: String(repeating: "_", count: range.length))
        }
        return NotificationText(masked as String).matches(Self.pattern).compactMap { match in
            func group(_ n: Int) -> String? {
                let range = match.range(at: n)
                return range.location == NSNotFound ? nil : masked.substring(with: range)
            }
            guard let number = group(4) else { return nil }
            let prefix = group(2), unit = group(5), suffix = group(6)
            let hasCurrency = prefix != nil || suffix != nil
            let isGrouped = number.range(of: #"^[1-9][0-9]{0,2}([.,][0-9]{3})+([.,][0-9]{2})?$"#, options: .regularExpression) != nil
            let isDecimal = currency.exponent == 2 && number.range(of: #"^[0-9]+[.,][0-9]{2}$"#, options: .regularExpression) != nil
            let isBare = !hasCurrency && unit == nil && !isGrouped && !isDecimal
            // "0123.456.789" is a phone number; "35000" may be a total, "12" is a count.
            if isBare, number.count < 4 || number.hasPrefix("0") || !number.allSatisfy(\.isNumber) { return nil }

            let sign = (group(1) ?? group(3))?.first.map { $0 == "+" ? Character("+") : "-" }
            return money(number, unit: unit, code: prefix ?? suffix).map {
                Row.Amount(money: $0, range: match.range, sign: sign, isBare: isBare)
            }
        }
    }

    private func money(_ number: String, unit: String?, code: String?) -> Money? {
        let known: Currency = switch code {
        case nil: currency
        case "$": Self.dollar(defaultCurrency)
        case "nz$": Currency(code: "NZD") ?? currency
        case "us$": Currency(code: "USD") ?? currency
        case "a$": Currency(code: "AUD") ?? currency
        case "s$": Currency(code: "SGD") ?? currency
        case "€": Currency(code: "EUR") ?? currency
        case "£": Currency(code: "GBP") ?? currency
        case "¥": Currency(code: "JPY") ?? currency
        case "₫", "d", "dong": .vnd
        case let code?: Currency(code: code.uppercased()) ?? currency
        }
        // Đồng has no decimals: "185,000.00" is 185,000.
        let whole = known.exponent == 0
            ? number.replacingOccurrences(of: #"(?<=[.,][0-9]{3})[.,]00$"#, with: "", options: .regularExpression) : number
        return AmountParser.parse(whole + (unit ?? ""), defaultCurrency: known)
    }
}
