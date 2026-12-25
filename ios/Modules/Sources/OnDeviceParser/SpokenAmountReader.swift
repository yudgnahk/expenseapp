import Core
import Foundation

/// Finds the amounts among the words of a spoken entry. See `SpokenTextParser`.
struct SpokenAmountReader {
    typealias Token = SpokenTextParser.Token

    enum Reading { case words(end: Int), amount(Money, end: Int), unclear }

    struct Number {
        /// In ten-thousandths, so "1,5 triệu" stays an integer.
        var value: Int64
        var end: Int
        var isDigits = false
        /// "một trăm hai" is 120 to most, 102 to some.
        var isLoose = false
        var isWhole: Bool { value % one == 0 }

        func isBetween(_ low: Int64, _ high: Int64) -> Bool {
            isWhole && value >= low * one && value < high * one && !isLoose
        }
    }

    let t: [Token]
    let defaultCurrency: Currency

    static let one: Int64 = 10_000
    private var one: Int64 { Self.one }

    // MARK: - Words

    static let units: [String: Int64] = [
        "một": 1, "hai": 2, "ba": 3, "bốn": 4, "năm": 5, "sáu": 6, "bảy": 7, "bẩy": 7, "tám": 8, "chín": 9,
    ]
    /// Forms used only after a ten: "hai mươi mốt", and short for it, "hai mốt".
    static let afterTen: [String: Int64] = ["mốt": 1, "tư": 4, "lăm": 5, "nhăm": 5]
    static let scales: [String: Int64] = [
        "k": 1_000, "ca": 1_000, "nghìn": 1_000, "ngàn": 1_000, "nghin": 1_000, "ngan": 1_000, "thousand": 1_000,
        "tr": 1_000_000, "triệu": 1_000_000, "trieu": 1_000_000, "củ": 1_000_000, "million": 1_000_000,
        "tỷ": 1_000_000_000, "tỉ": 1_000_000_000,
    ]
    static let currencies: [String: String] = AmountParser.suffixCurrency.merging(
        ["đô": "USD", "dollar": "USD", "dollars": "USD", "euro": "EUR", "euros": "EUR"]) { known, _ in known }
    /// "đô Úc" is another currency than "đô".
    static let dollars: [String: String] = ["mỹ": "USD", "úc": "AUD", "sing": "SGD", "singapore": "SGD", "canada": "",
                                            "hồng": "", "hong": "", "hongkong": "", "đài": "", "new": "", "nz": ""]
    /// Before another number they change the amount: "30 đến 35 nghìn", "10 nghìn nhân 2", "một phẩy hai triệu".
    static let joiners: Set<String> = [
        "phẩy", "phảy", "chấm", "đến", "tới", "hay", "hoặc", "nhân", "x", "trừ", "cộng", "chia",
        "and", "or", "to", "times", "plus", "minus", "-",
    ]
    /// After a number they make it an amount this parser can't express.
    static let otherUnits: Set<String> = [
        "vạn", "xu", "cent", "cents", "yên", "yen", "won", "tệ", "yuan", "bảng", "pound", "pounds", "bạt", "baht",
        "rúp", "ringgit", "kíp", "riel", "franc", "peso",
    ]
    static let half: Set<String> = ["rưỡi", "rưởi"]
    /// Parts of a number that stand alone only when the number around them was not understood.
    static let strayParts: Set<String> = half.union([
        "mươi", "chục", "trăm", "nghìn", "ngàn", "nghin", "ngan", "triệu", "trieu", "tỷ", "tỉ", "thousand", "million",
    ])
    /// What follows is a name, not a count: "tháng mười hai", "quận 3".
    static let labels: Set<String> = ["tháng", "ngày", "mùng", "mồng", "thứ", "quận", "lớp", "tầng", "phòng", "số"]

    /// The word at `j` when it continues the phrase that ends just before it.
    private func key(_ j: Int) -> String? { j < t.count && !t[j - 1].endsClause ? t[j].key : nil }

    private func isHalf(_ j: Int) -> Bool { key(j).map(Self.half.contains) ?? false }

    // MARK: - Numbers

    /// 1 to 99 in words.
    private func small(_ j: Int) -> (value: Int64, end: Int)? {
        guard j < t.count else { return nil }
        var ten: Int64 = 1, end = j + 1
        if t[j].key != "mười" {
            guard let unit = Self.units[t[j].key] else { return nil }
            if let last = key(end).flatMap({ Self.afterTen[$0] }), unit > 1 { return (unit * 10 + last, end + 1) }
            if key(end) == "chục" { return (unit * 10, end + 1) }
            guard key(end) == "mươi" else { return (unit, end) }
            (ten, end) = (unit, end + 1)
        }
        // "năm" after a ten is "years", or a mistake for "lăm".
        if let k = key(end), k != "năm", let last = lastDigit(k) { return (ten * 10 + last, end + 1) }
        return (ten * 10, end)
    }

    private func lastDigit(_ word: String) -> Int64? { Self.afterTen[word] ?? Self.units[word] }

    /// A number below 1000 in words, or one written in digits.
    func number(_ i: Int) -> Number? {
        let word = t[i].key, hundreds: Int64
        if word.first?.isASCII == true, word.first?.isNumber == true {
            guard let written = written(word) else { return nil }
            let isDigit = written < 10 * one && written % one == 0
            if key(i + 1) == "chục", written < 10 * one { return Number(value: written * 10, end: i + 2) }
            guard key(i + 1) == "trăm", isDigit else { return Number(value: written, end: i + 1, isDigits: true) }
            hundreds = written / one * 100
        } else {
            guard key(i + 1) == "trăm", let unit = word == "không" ? 0 : Self.units[word] else {
                return small(i).map { Number(value: $0.value * one, end: $0.end) }
            }
            hundreds = unit * 100
        }
        let end = i + 2
        if isHalf(end) { return Number(value: (hundreds + 50) * one, end: end + 1) }
        if key(end) == "linh" || key(end) == "lẻ", let last = key(end + 1).flatMap(lastDigit) {
            return Number(value: (hundreds + last) * one, end: end + 2)
        }
        if key(end) != nil, let rest = small(end) {
            return Number(value: (hundreds + rest.value) * one, end: rest.end, isLoose: rest.value < 10)
        }
        return Number(value: hundreds * one, end: end)
    }

    /// "35", "1.200.000" or "1,5" in ten-thousandths.
    private func written(_ word: String) -> Int64? {
        guard word.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }),
              !(word.hasPrefix("0") && word.dropFirst().first?.isNumber ?? false),
              let (mantissa, scale) = AmountParser.parseDecimal(word), scale <= 4, mantissa < 1_000_000_000_000
        else { return nil }
        return NSDecimalNumber(decimal: mantissa * pow(10, 4 - scale)).int64Value
    }

    private func startsNumber(_ j: Int) -> Bool { key(j) != nil && number(j) != nil }

    /// Whether the word at `j` belongs to the number before it in a way that is not understood.
    private func changes(_ j: Int) -> Bool {
        guard let k = key(j) else { return false }
        if Self.otherUnits.contains(k) || (Self.joiners.contains(k) && startsNumber(j + 1)) { return true }
        return k.first == "x" && k.dropFirst().first.map { $0.isASCII && $0.isNumber } ?? false
    }

    // MARK: - Amounts

    /// Reads the token at `i`: an amount, plain words (a count like "hai" in "hai ly" is one), or unclear.
    func read(_ i: Int) -> Reading {
        let word = t[i].key
        if Self.strayParts.contains(word) || word == "mỗi" { return .unclear }
        guard let part = number(i) else { return readWord(i) }

        var total = part.value, end = part.end, hasUnit = false
        if changes(end) { return .unclear }
        let isShift = key(end) == "ca" && part.value < 10 * one // "trực hai ca"
        if !isShift, let step = scale(end) {
            guard let sum = withUnits(part, step) else { return .unclear }
            (total, end) = sum
            hasUnit = true
        }
        if let (code, next) = currency(end) {
            guard hasUnit || !part.isLoose, let currency = Currency(code: code) else { return .unclear }
            return finish(total, currency, next)
        }
        if hasUnit { return finish(total, defaultCurrency, end) }
        // "35.000" says what it is. "50" may mean 50 nghìn, and "2 ly" is a count.
        let isGrouped = word.contains(".") && total >= 1_000 * one
        if part.isDigits, part.isWhole, defaultCurrency.exponent == 0,
           isGrouped || (total >= 10_000 * one && total % (1_000 * one) == 0) {
            return finish(total, defaultCurrency, end)
        }
        if key(end) == "lần" { return .unclear } // each time, or in total?
        // "cho ba 200 nghìn" is for a person; "ba hai nghìn" and "sáu trăm 35 nghìn" are not clear.
        if startsNumber(end), word != "ba" || end > i + 1 || t[end].key.first?.isNumber != true { return .unclear }
        return .words(end: end)
    }

    /// A token that is not a number: "$12.50" and "1tr2" are amounts, "tháng" may name the number after it.
    private func readWord(_ i: Int) -> Reading {
        let word = t[i].key
        let found = AmountParser.findAll(in: word, defaultCurrency: defaultCurrency)
        if found.count == 1, found[0].explicit, found[0].range.length == (word as NSString).length {
            let money = found[0].money
            guard money.minor < Int64.max / one else { return .unclear }
            return finish(money.minor * one / minorPerMajor(money.currency), money.currency, i + 1)
        }
        guard Self.labels.contains(word), key(i + 1) != nil, let name = number(i + 1) else { return .words(end: i + 1) }
        if scale(name.end) == nil { return .words(end: name.end) }
        return word == "số" ? .words(end: i + 1) : .unclear
    }

    /// "củ" is also a bulb and "ca" a shift: they count as a unit only at the end, or before the rest of a number.
    private func scale(_ j: Int) -> Int64? {
        guard let k = key(j), let scale = Self.scales[k] else { return nil }
        if k == "củ" || k == "ca", key(j + 1) != nil, !isHalf(j + 1), !startsNumber(j + 1) { return nil }
        return scale
    }

    private func currency(_ j: Int) -> (code: String, end: Int)? {
        guard let k = key(j), let code = Self.currencies[k], !(k == "đồng" && key(j + 1) == "hồ") else { return nil }
        guard k == "đô" else { return (code, j + 1) }
        let end = key(j + 1) == "la" ? j + 2 : j + 1
        if let country = key(end), let other = Self.dollars[country] { return (other, end + 1) }
        return (code, end)
    }

    /// Adds up "một triệu hai trăm nghìn", from its first number and that number's unit.
    private func withUnits(_ first: Number, _ firstStep: Int64) -> (total: Int64, end: Int)? {
        var part = first, step = firstStep, last = Int64.max, total: Int64 = 0
        while true {
            guard step < last, !part.isLoose, part.value < 1_000 * one, part.isWhole || last == .max else { return nil }
            total += part.value * step
            last = step
            let end = part.end + 1
            if isHalf(end) { return part.isWhole ? (total + step / 2 * one, end + 1) : nil }
            if last >= 1_000_000, let extra = key(end).flatMap({ Self.afterTen[$0] }), t[end].endsClause {
                return part.isWhole ? (total + extra * one * (last / 10), end + 1) : nil // "ba triệu tư"
            }
            guard key(end) != nil, let rest = number(end) else { return (total, end) }
            guard part.isWhole else { return nil }
            if let next = scale(rest.end) {
                (part, step) = (rest, next)
                continue
            }
            // The unit left out: "một triệu hai" and "một triệu hai trăm" are both 1.200.000.
            let isLast = t[rest.end - 1].endsClause
            if last == 1_000, rest.isBetween(100, 1_000) { return (total + rest.value, rest.end) }
            guard last >= 1_000_000, isLast else { return nil }
            if rest.isBetween(1, 10) { return (total + rest.value * (last / 10), rest.end) }
            return rest.isBetween(100, 1_000) ? (total + rest.value * (last / 1_000), rest.end) : nil
        }
    }

    /// The amount, unless something still belongs to it: "12 đô rưỡi", "35 nghìn 2 ly".
    private func finish(_ value: Int64, _ currency: Currency, _ end: Int) -> Reading {
        if isHalf(end) || key(end) == "linh" || key(end) == "lẻ" || startsNumber(end) || changes(end) { return .unclear }
        if key(end).map({ Self.afterTen[$0] != nil }) ?? false { return .unclear }
        let factor = minorPerMajor(currency)
        guard value > 0, value <= Int64.max / factor, value * factor % one == 0 else { return .unclear }
        // Nobody pays 7 đồng: a unit was left out.
        if currency == .vnd, value < 100 * one { return .unclear }
        return .amount(Money(minor: value * factor / one, currency: currency), end: end)
    }

    private func minorPerMajor(_ currency: Currency) -> Int64 {
        NSDecimalNumber(decimal: pow(10, currency.exponent)).int64Value
    }
}
