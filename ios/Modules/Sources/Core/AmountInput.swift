import Foundation

/// The amount being typed on the keypad. It is kept as digits, so the result is exact minor units and never a Double.
public struct AmountInput: Hashable, Sendable {
    public enum Key: Hashable, Sendable {
        case digit(Int)
        /// "000", for currencies without decimals.
        case thousand
        case separator
        case backspace
    }

    static let maxWholeDigits = 12

    public private(set) var currency: Currency
    private var whole = ""
    /// Nil until the separator is pressed. May hold more digits than the currency shows, so switching back loses nothing.
    private var fraction: String?
    private var shownFraction: String? {
        currency.exponent == 0 ? nil : fraction.map { String($0.prefix(currency.exponent)) }
    }
    /// True for a saved amount nobody has touched: the first digit then starts a new number.
    private var isLoaded = false

    public init(currency: Currency) {
        self.currency = currency
    }

    public init(_ money: Money) {
        currency = money.currency
        let digits = String(money.minor.magnitude)
        let exponent = money.currency.exponent
        let padded = String(repeating: "0", count: max(0, exponent + 1 - digits.count)) + digits
        whole = String(padded.dropLast(exponent))
        if exponent > 0, padded.suffix(exponent).contains(where: { $0 != "0" }) { fraction = String(padded.suffix(exponent)) }
        isLoaded = true
    }

    /// Nil while there is nothing to save: an empty or zero amount.
    public var money: Money? {
        let decimals = (shownFraction ?? "").padding(toLength: currency.exponent, withPad: "0", startingAt: 0)
        guard let minor = Int64(whole + decimals), minor > 0 else { return nil }
        return Money(minor: minor, currency: currency)
    }

    public mutating func press(_ key: Key) {
        // "000" and backspace change the saved number; anything else starts a new one.
        if isLoaded, key != .backspace, key != .thousand {
            whole = ""
            fraction = nil
        }
        fraction = shownFraction
        isLoaded = false
        switch key {
        case .digit(let d) where (0...9).contains(d):
            if let decimals = fraction {
                if decimals.count < currency.exponent { fraction = decimals + String(d) }
            } else if whole == "0" || whole.isEmpty {
                whole = String(d)
            } else if whole.count < Self.maxWholeDigits {
                whole += String(d)
            }
        case .digit:
            break
        case .thousand:
            guard fraction == nil, !whole.isEmpty, whole != "0", whole.count + 3 <= Self.maxWholeDigits else { return }
            whole += "000"
        case .separator:
            guard currency.exponent > 0, fraction == nil else { return }
            if whole.isEmpty { whole = "0" }
            fraction = ""
        case .backspace:
            if let decimals = fraction {
                fraction = decimals.isEmpty ? nil : String(decimals.dropLast())
            } else {
                whole = String(whole.dropLast())
            }
        }
    }

    /// Keeps the number the user typed: 35 VND becomes 35 USD.
    public mutating func setCurrency(_ new: Currency) {
        currency = new
    }

    /// What has been typed so far, grouped for the locale: "35.000", "12,5".
    public func text(locale: Locale = .current) -> String {
        let number = (Int64(whole) ?? 0).formatted(.number.locale(locale))
        guard let shownFraction else { return number }
        return number + (locale.decimalSeparator ?? ".") + shownFraction
    }
}
