import Foundation
import Testing
@testable import Core

@Suite struct MoneyTests {
    @Test func currencyExponents() {
        #expect(Currency.vnd.exponent == 0)
        #expect(Currency.usd.exponent == 2)
        #expect(Currency(code: "nzd")?.code == "NZD")
        #expect(Currency(code: "XXX") == nil)
    }

    @Test func decimalValue() {
        #expect(Money(minor: 1_250, currency: .usd).decimal == Decimal(string: "12.5"))
        #expect(Money(minor: 35_000, currency: .vnd).decimal == 35_000)
    }

    @Test func formatsVietnameseDong() {
        let text = Money(minor: 35_000, currency: .vnd).formatted(locale: Locale(identifier: "vi_VN"))
        #expect(text.contains("35.000"))
    }

    @Test func uuidV7IsVersion7AndTimeOrdered() {
        let a = UUIDv7.make(now: Date(timeIntervalSince1970: 1_000))
        let b = UUIDv7.make(now: Date(timeIntervalSince1970: 2_000))
        #expect(a.uuidString.dropFirst(14).first == "7")
        #expect(a.uuidString < b.uuidString)
    }
}
