import Foundation

/// An ISO 4217 currency the app supports, with its number of minor-unit decimals.
/// Keep in step with `currencyExponent` in backend/internal/parse/amount.go.
public struct Currency: Hashable, Sendable, Codable, CustomStringConvertible {
    public let code: String
    public let exponent: Int

    public init?(code: String) {
        let upper = code.uppercased()
        guard let exp = Currency.exponents[upper] else { return nil }
        self.code = upper
        self.exponent = exp
    }

    public var description: String { code }

    public static let vnd = Currency(code: "VND")!
    public static let usd = Currency(code: "USD")!
    public static let nzd = Currency(code: "NZD")!

    static let exponents: [String: Int] = [
        "VND": 0, "JPY": 0, "KRW": 0,
        "USD": 2, "NZD": 2, "AUD": 2, "EUR": 2, "GBP": 2, "SGD": 2, "THB": 2, "CNY": 2,
    ]

    /// Every currency the app supports, by code.
    public static let supported: [Currency] = exponents.keys.sorted().compactMap { Currency(code: $0) }

    public init(from decoder: Decoder) throws {
        let code = try decoder.singleValueContainer().decode(String.self)
        guard let c = Currency(code: code) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unsupported currency \(code)"))
        }
        self = c
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(code)
    }
}

/// Money as an integer count of minor units. Never use Double for money.
/// 35.000 ₫ is `Money(minor: 35_000, currency: .vnd)`; $12.50 is `Money(minor: 1_250, currency: .usd)`.
public struct Money: Hashable, Sendable, Codable {
    public var minor: Int64
    public var currency: Currency

    public init(minor: Int64, currency: Currency) {
        self.minor = minor
        self.currency = currency
    }

    /// The amount in major units, for display only.
    public var decimal: Decimal {
        Decimal(minor) / pow(10, currency.exponent)
    }

    /// Formats for the user's locale, e.g. "35.000 ₫" or "$12.50".
    public func formatted(locale: Locale = .current) -> String {
        decimal.formatted(.currency(code: currency.code).locale(locale).precision(.fractionLength(currency.exponent)))
    }
}
