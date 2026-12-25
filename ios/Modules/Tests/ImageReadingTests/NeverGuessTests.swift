import BankNotifications
import Core
import Foundation
import Testing
@testable import ImageReading

/// Screens where a wrong amount could be logged without asking. Every one is made up.
@Suite struct NeverGuessTests {
    typealias Line = ScreenCase.Line

    struct Trap: Sendable, CustomTestStringConvertible {
        var name: String
        var lines: [Line]
        /// The only amount that may be logged without asking; nil when the user must be asked.
        var sure: Int64?
        /// Figures the user must be able to pick.
        var offers: [Int64] = []
        var testDescription: String { name }
    }

    private static let done = Line("Giao dịch thành công")

    static let traps: [Trap] = [
        .init(name: "hotline", lines: [done, Line("Số tiền", "90.000 VND"), Line("Tổng đài: 19001234")], sure: 90_000),
        .init(name: "spaced hotline", lines: [done, Line("Số tiền", "90.000 VND"), Line("Tổng đài hỗ trợ 1900 5454 13")], sure: 90_000),
        .init(name: "money left", lines: [done, Line("50.000đ", size: 1.8), Line("Số tiền còn lại", "4.200.000đ")], sure: 50_000),
        .init(name: "cart, button beside the total", lines: [Line("Giỏ hàng"), Line("Tổng thanh toán 215.000đ", "Đặt hàng")], offers: [215_000]),
        .init(name: "cart, count in the button", lines: [Line("Tổng thanh toán", "215.000đ"), Line("Mua hàng (2)")], offers: [215_000]),
        .init(name: "order not paid", lines: [Line("Chưa thanh toán"), Line("Tổng thanh toán", "215.000đ")], offers: [215_000]),
        .init(name: "bill with no word on payment", lines: [Line("Đơn hàng mẫu"), Line("Tổng thanh toán", "215.000đ")], offers: [215_000]),
        .init(name: "card statement", lines: [
            Line("Tổng số tiền phải thanh toán", "5.000.000đ"), Line("Thanh toán tối thiểu", "250.000đ"), Line("Đến hạn", "05/01/2027"),
        ], offers: [5_000_000]),
        .init(name: "not finished", lines: [Line("Giao dịch chưa hoàn tất"), Line("Số tiền", "90.000 VND")], offers: [90_000]),
        .init(name: "being processed", lines: [Line("Giao dịch đang được xử lý"), Line("Số tiền", "90.000 VND")], offers: [90_000]),
        .init(name: "rupiah", lines: [done, Line("Rp 150.000")]),
        .init(name: "Hong Kong dollars", lines: [Line("Payment successful"), Line("HK$1,200.00")]),
        .init(name: "Canadian dollars", lines: [Line("Payment successful"), Line("CAD 1,250.00")]),
        .init(name: "Canadian dollars named beside a dollar sign", lines: [Line("Payment successful"), Line("Total CAD", "$12.50")]),
        .init(name: "won", lines: [Line("Payment successful"), Line("₩35,000")]),
        .init(name: "price range", lines: [Line("Giá tốt hôm nay"), Line("99.000đ - 199.000đ")], offers: [99_000, 199_000]),
        .init(name: "price range without spaces", lines: [Line("Giá tốt hôm nay"), Line("99.000đ-199.000đ")], offers: [99_000, 199_000]),
        .init(name: "voucher badge", lines: [Line("Ưu đãi mẫu"), Line("-50.000đ")], offers: [50_000]),
        .init(name: "card charge after the total", lines: [
            done, Line("Tổng cộng", "100.000đ"), Line("VAT", "8.000đ"), Line("Thanh toán thẻ", "108.000đ"),
        ], offers: [100_000, 108_000]),
        .init(name: "delivery fee after the total", lines: [done, Line("Tổng cộng", "100.000đ"), Line("Phí giao hàng", "15.000đ")],
              offers: [100_000, 115_000]),
        .init(name: "part paid", lines: [Line("Tổng cộng", "9.000.000đ"), Line("Đã thanh toán", "3.000.000đ")], offers: [9_000_000, 3_000_000]),
        .init(name: "split number, first mark lost", lines: [done, Line("Số tiền", "1 250.000 VND")], offers: [250_000, 1_250_000]),
        .init(name: "split number, last mark lost", lines: [done, Line("Số tiền", "2.500 000 VND")], sure: 2_500_000),
        .init(name: "top-up", lines: [Line("Nạp tiền thành công"), Line("500.000đ")], offers: [500_000]),
        .init(name: "cash withdrawal", lines: [Line("Rút tiền thành công"), Line("500.000đ")], offers: [500_000]),
        .init(name: "savings", lines: [Line("Mở tiết kiệm thành công"), Line("50.000.000đ")], offers: [50_000_000]),
        .init(name: "phone top-up is a purchase", lines: [Line("Nạp tiền điện thoại thành công"), Line("50.000đ")], sure: 50_000),
        .init(name: "two equal payments", lines: [
            Line("Thanh toán thành công"), Line("90.000đ"), Line("Thanh toán thành công"), Line("90.000đ"),
        ], offers: [90_000]),
    ]

    private func read(_ lines: [Line]) -> [ImagePayment] {
        let screen = ScreenCase(name: "", lines: lines, expect: .nothing)
        guard case .payments(let found, _) = ScreenReader(timeZone: ScreenCase.zone).read(screen.pieces, now: ScreenCase.now) else { return [] }
        return found
    }

    @Test(arguments: traps) func asksOrReadsItRight(_ trap: Trap) {
        let found = read(trap.lines)
        let logged = found.count == 1 ? found.filter(\.isSure).compactMap { $0.money?.minor } : []
        #expect(logged == [trap.sure].compactMap { $0 }, "\(found)")
        let offered = found.flatMap { $0.choices.map(\.minor) }
        let missing = trap.offers.filter { !offered.contains($0) }
        #expect(missing.isEmpty, "offered \(offered)")
    }

    @Test func paidScreensNeedNoQuestion() {
        for screen in ScreenCase.transfers {
            guard case .paid = screen.expect else { continue }
            let found = read(screen.lines).first
            #expect(found?.isSure == true, "\(screen.name): \(String(describing: found))")
        }
        // A paper receipt does not say whether this phone's owner paid it.
        let receipt = read(ScreenCase.receipts[1].lines).first
        #expect(receipt?.isClear == true && receipt?.isSure == false)
    }

    @Test func aShortHistoryWithADayTotalIsAList() {
        for sign in ["-", ""] {
            let found = read([
                Line("Hôm nay", "Tổng: 87.000đ"), Line("Quán Cơm Mẫu", sign + "32.000đ"), "08:15", Line("Trà Sữa Mẫu", sign + "55.000đ"), "09:20",
            ])
            #expect(found.map { $0.money?.minor } == [32_000, 55_000])
        }
    }

    @Test func theDollarNamedInTheImageCounts() {
        #expect(read([Line("Payment successful"), Line("Total NZD", "$12.50")]).first?.money == Money(minor: 1_250, currency: .nzd))
    }

    @Test func openAllDayIsNotADate() throws {
        let dated = try #require(read([Line("Hỗ trợ 24/7"), Self.done, Line("64.000đ"), Line("12:45 24/12/2026")]).first)
        #expect(dated.moment.date == CalendarDay(year: 2026, month: 12, day: 24)?.date(hour: 12, minute: 45, in: ScreenCase.zone))
        #expect(read([Line("Hỗ trợ 24/7"), Self.done, Line("64.000đ")]).first?.moment.precision == .unknown)
    }

    @Test func theRecipientsLabelIsNotIncome() {
        for label in ["Người nhận tiền", "Tài khoản nhận tiền"] {
            #expect(read([Self.done, Line(label, "NGUYEN VAN MAU"), Line("64.000đ")]).first?.direction == .spent, "\(label)")
        }
        #expect(read([Self.done, Line("185.000đ"), Line("Hoàn tiền", "2.000đ")]).first?.direction == .spent)
    }

    @Test(arguments: [("35k", "85k"), ("1,5 triệu", "1,6 triệu")]) func shortNumbersThatDisagreeAskToo(_ one: String, _ other: String) {
        func pieces(_ amount: String) -> [TextPiece] {
            ScreenCase(name: "", lines: [Self.done, Line("Số tiền", amount)], expect: .nothing).pieces
        }
        let merged = ImageText.merge(pieces(one), pieces(other))
        guard case .payments(let found, _) = ScreenReader(timeZone: ScreenCase.zone).read(merged, now: ScreenCase.now) else {
            Issue.record("nothing read")
            return
        }
        #expect(found.first?.money == nil && found.first?.choices.count == 2)
    }
}
