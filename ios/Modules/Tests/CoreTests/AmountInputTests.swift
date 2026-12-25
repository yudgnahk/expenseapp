import Core
import Foundation
import Testing

@Suite struct AmountInputTests {
    private static let vi = Locale(identifier: "vi_VN")

    private func typed(_ keys: [AmountInput.Key], _ currency: Currency = .vnd) -> AmountInput {
        var input = AmountInput(currency: currency)
        keys.forEach { input.press($0) }
        return input
    }

    @Test func typesDong() {
        let input = typed([.digit(3), .digit(5), .thousand])
        #expect(input.money == Money(minor: 35_000, currency: .vnd))
        #expect(input.text(locale: Self.vi) == "35.000")
        // Dong has no decimals.
        #expect(typed([.digit(5), .separator, .digit(1)]).money == Money(minor: 51, currency: .vnd))
    }

    @Test func typesDecimals() {
        #expect(typed([.digit(1), .digit(2), .separator, .digit(5)], .usd).money == Money(minor: 1_250, currency: .usd))
        #expect(typed([.separator, .digit(0), .digit(5), .digit(9)], .usd).money == Money(minor: 5, currency: .usd))
        #expect(typed([.digit(1), .separator], .usd).text(locale: Self.vi) == "1,")
        #expect(typed([.digit(1), .separator, .digit(0)], .usd).text(locale: Self.vi) == "1,0")
    }

    @Test func nothingOrZeroIsNoAmount() {
        #expect(typed([]).money == nil)
        #expect(typed([]).text(locale: Self.vi) == "0")
        #expect(typed([.digit(0), .thousand]).money == nil)
        #expect(typed([.backspace]).money == nil)
        #expect(typed([.digit(0), .digit(7)]).money == Money(minor: 7, currency: .vnd))
    }

    @Test func backspaceUndoesOneKey() {
        let input = typed([.digit(1), .digit(2), .separator, .digit(5), .backspace, .backspace, .backspace], .usd)
        #expect(input.money == Money(minor: 100, currency: .usd))
    }

    @Test func veryLongNumbersStop() {
        let input = typed(Array(repeating: .digit(9), count: 30) + [.thousand])
        #expect(input.money == Money(minor: 999_999_999_999, currency: .vnd))
    }

    @Test func aSavedAmountIsReplacedByTheFirstDigitAndShortenedByBackspace() {
        var input = AmountInput(Money(minor: 45_000, currency: .vnd))
        #expect(input.money == Money(minor: 45_000, currency: .vnd))
        input.press(.backspace)
        #expect(input.money == Money(minor: 4_500, currency: .vnd))
        input = AmountInput(Money(minor: 45_000, currency: .vnd))
        input.press(.digit(6))
        input.press(.thousand)
        #expect(input.money == Money(minor: 6_000, currency: .vnd))
        input = AmountInput(Money(minor: 45, currency: .vnd))
        input.press(.thousand)
        #expect(input.money == Money(minor: 45_000, currency: .vnd))
    }

    @Test(arguments: [1, 5, 50, 100, 1_205, 1_250, 99_999]) func savedCentsComeBackExactly(minor: Int64) {
        #expect(AmountInput(Money(minor: minor, currency: .usd)).money == Money(minor: minor, currency: .usd))
    }

    @Test func changingTheCurrencyKeepsTheNumber() {
        var input = typed([.digit(1), .digit(2), .separator, .digit(5)], .usd)
        input.setCurrency(.vnd)
        #expect(input.money == Money(minor: 12, currency: .vnd))
        #expect(input.text(locale: Self.vi) == "12")
        input.setCurrency(.nzd)
        #expect(input.money == Money(minor: 1_250, currency: .nzd), "switching back loses nothing")
        input.setCurrency(.vnd)
        input.press(.digit(3))
        #expect(input.money == Money(minor: 123, currency: .vnd))
    }
}
