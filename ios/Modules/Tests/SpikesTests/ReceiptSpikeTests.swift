import Core
import Foundation
import Testing
@testable import Spikes

/// Spike 3 on CI: the total-picking rules on typed text, then Vision on drawn receipts.
/// Real photos are measured on the iPhone (docs/spikes/week1.md).
@Suite struct ReceiptSpikeTests {
    @Test func picksTheTotalNotTheCashOrChange() {
        let rows = ["QUÁN CÀ PHÊ", "Bạc xỉu  35.000", "Tổng cộng:  75.000", "Tiền khách đưa:  100.000", "Tiền thối lại:  25.000"]
        #expect(ReceiptAmountGuesser.guess(rows: rows)?.money == Money(minor: 75_000, currency: .vnd))
    }

    @Test func totalWithVATInTheLabelStillCounts() {
        let rows = ["Thành tiền  1.250.000", "Giảm giá 10%  -125.000", "Tổng cộng (đã gồm VAT)  1.125.000 VND"]
        #expect(ReceiptAmountGuesser.guess(rows: rows)?.money == Money(minor: 1_125_000, currency: .vnd))
    }

    @Test func amountOnTheRowAfterTheLabel() {
        let rows = ["Tổng thanh toán", "286.740 đ"]
        #expect(ReceiptAmountGuesser.guess(rows: rows)?.money == Money(minor: 286_740, currency: .vnd))
    }

    @Test func transferWithoutLabelIgnoresBalanceAndFee() {
        let rows = ["Chuyển tiền thành công", "-2.500.000 VND", "Phí giao dịch  0 VND", "Số dư  9.800.000 VND"]
        let guess = ReceiptAmountGuesser.guess(rows: rows)
        #expect(guess?.money == Money(minor: 2_500_000, currency: .vnd))
        #expect(guess?.reason == "largest")
    }

    @Test func subtotalIsNotTotal() {
        let rows = ["Subtotal  $11.00", "Tax  $1.50", "Total  $12.50"]
        #expect(ReceiptAmountGuesser.guess(rows: rows)?.money == Money(minor: 1_250, currency: .usd))
    }

    @Test func ignoresUnitsThatAreNotMoney() {
        let rows = ["Điện tiêu thụ  312 kWh", "Tổng tiền thanh toán:  845.316 đ"]
        #expect(ReceiptAmountGuesser.guess(rows: rows)?.money == Money(minor: 845_316, currency: .vnd))
    }

    @Test func everySampleRendersAndItsOwnTextGivesTheExpectedTotal() {
        for sample in SyntheticReceipt.samples {
            #expect(sample.render() != nil, "\(sample.id) did not render")
            let rows = sample.lines.map { [$0.left, $0.right].compactMap { $0 }.joined(separator: "  ") }
            #expect(ReceiptAmountGuesser.guess(rows: rows)?.money == sample.expected, "\(sample.id)")
        }
    }

    /// Measures Vision on the drawn samples. Prints a SPIKE3 line per sample for the CI summary.
    @Test func visionReadsTheDrawnSamples() async throws {
        let languages = ReceiptOCR.supportedLanguages()
        print("SPIKE3: Vision accurate languages: \(languages.joined(separator: ", "))")
        print("SPIKE3: Vietnamese supported: \(languages.contains("vi-VT") ? "yes" : "no")")

        var correct = 0
        for sample in SyntheticReceipt.samples {
            let image = try #require(sample.render())
            let result = try await ReceiptOCR.recognize(image)
            let guess = ReceiptAmountGuesser.guess(rows: result.rows)
            let ok = guess?.money == sample.expected
            if ok { correct += 1 }
            let got = guess.map { "\($0.money.minor) \($0.money.currency.code) via \($0.reason)" } ?? "none"
            print("SPIKE3: \(ok ? "OK  " : "MISS") \(sample.id): got \(got), want \(sample.expected.minor) "
                + "\(sample.expected.currency.code), \(String(format: "%.2f", result.seconds)) s, "
                + "rows: \(result.rows.joined(separator: " | "))")
        }
        let accuracy = Double(correct) / Double(SyntheticReceipt.samples.count)
        print("SPIKE3: amount right on \(correct) of \(SyntheticReceipt.samples.count) drawn samples")
        // Clean, drawn text: anything below this means the pipeline itself is broken.
        #expect(accuracy >= 0.75)
    }
}
