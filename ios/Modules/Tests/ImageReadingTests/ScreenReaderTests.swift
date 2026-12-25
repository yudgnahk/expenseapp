import BankNotifications
import Core
import Foundation
import Testing
@testable import ImageReading

@Suite struct ScreenReaderTests {
    private let reader = ScreenReader(timeZone: ScreenCase.zone)

    private func payments(_ lines: [ScreenCase.Line]) -> [ImagePayment] {
        let made = ScreenCase(name: "", lines: lines, expect: .nothing)
        guard case .payments(let found, _) = reader.read(made.pieces, now: ScreenCase.now) else { return [] }
        return found
    }

    private func time(_ day: Int, _ hour: Int, _ minute: Int) -> Date? {
        CalendarDay(year: 2026, month: 12, day: day)?.date(hour: hour, minute: minute, in: ScreenCase.zone)
    }

    @Test(arguments: ScreenCase.all) func readsTheMadeUpScreen(_ screen: ScreenCase) {
        check(reader.read(screen.pieces, now: ScreenCase.now), screen)
    }

    @Test func readsDayTimeAccountAndNote() throws {
        let found = try #require(payments([
            .init("Giao dịch thành công"), .init("Số tiền", "185.000 VND"), .init("Từ tài khoản", "0011 2233 4455"),
            .init("Đến tài khoản", "9988 7766 5544"), .init("Nội dung", "an trua"), .init("Thời gian", "12:45 24/12/2026"),
        ]).first)
        #expect(found.moment.date == time(24, 12, 45))
        #expect(found.moment.precision == .minute)
        #expect(found.last4 == "4455")
        #expect(found.note == "an trua")
    }

    @Test func thePhoneClockIsNotThePaymentTime() throws {
        let clock = TextPiece("9:41", x: 0.1, y: 0.02, width: 0.1, height: 0.015)
        let screen = ScreenCase(name: "", lines: [.init("Thanh toán thành công"), .init("64.000đ")], expect: .nothing)
        guard case .payments(let found, _) = reader.read([clock] + screen.pieces, now: ScreenCase.now) else { Issue.record("nothing read"); return }
        #expect(found.first?.moment == PaymentMoment(ScreenCase.now, .unknown))
    }

    @Test func historyRowsKeepTheirOwnNameAndTime() {
        let found = payments(ScreenCase.histories[0].lines)
        #expect(found.map(\.payee) == ["Quán Cơm Mẫu", "Lương tháng 12", "Siêu Thị Mẫu An"])
        #expect(found.map(\.direction) == [.spent, .received, .spent])
        #expect(found.map(\.moment.date) == [time(25, 12, 10), time(25, 9, 0), time(24, 19, 5)])

        let above = payments(ScreenCase.histories[2].lines)
        #expect(above.map(\.payee) == ["THANH TOAN QR QUAN COM MAU", "CHUYEN TIEN AN UONG", "MUA SAM CUA HANG MAU"])
        #expect(above.map(\.moment.date) == [time(25, 10, 15), time(24, 20, 40), time(24, 8, 5)])
    }

    @Test func aFailedRowInAHistoryIsMarked() {
        let found = payments([
            .init("Quán Cơm Mẫu", "-85.000 đ"), "12:10 25/12/2026", .init("Trà Sữa Mẫu", "-55.000 đ"), "11:00 25/12/2026", "Thất bại",
        ])
        #expect(found.map(\.isClear) == [true, false])
        #expect(found.last?.doubts == [.notCompleted])
    }

    // MARK: - What text recognition gets wrong

    @Test(arguments: [("185.OOO VND", 185_000), ("l25.000 đ", 125_000), ("185. 000 VNÐ", 185_000), ("1 250 000 đ", 1_250_000),
                      ("185.000 ł", 185_000), ("1.200.000,00 VND", 1_200_000), ("35k", 35_000), ("1,5 triệu", 1_500_000)] as [(String, Int64)])
    func repairsLookAlikeCharacters(_ written: String, _ expected: Int64) {
        #expect(payments([.init("Giao dịch thành công"), .init("Số tiền", written)]).first?.money?.minor == expected, "\(written)")
    }

    @Test func phoneAndAccountNumbersAreNotMoney() {
        let found = payments([
            .init("CỬA HÀNG MẪU"), .init("Hotline: 1900.123.456"), .init("STK: 123.456.789"), .init("MST 0312345678"), .init("Tổng cộng", "75.000"),
        ])
        #expect(found.first?.choices == [Money(minor: 75_000, currency: .vnd)])
    }

    @Test func aLineOnlyTheSecondReadingFoundIsKept() {
        let full = ScreenCase.transfers[0].pieces
        let dropped = full.filter { !$0.text.contains("2.500.000") }
        check(reader.read(ImageText.merge(dropped, full), now: ScreenCase.now), ScreenCase.transfers[0])
        check(reader.read(ImageText.merge(full, dropped), now: ScreenCase.now), ScreenCase.transfers[0])
    }

    @Test func twoReadingsThatDisagreeAskTheUser() {
        let first = ScreenCase.transfers[1].pieces
        let second = first.map { piece in
            var piece = piece
            piece.text = piece.text.replacingOccurrences(of: "185.000", with: "135.000")
            return piece
        }
        check(reader.read(ImageText.merge(first, second), now: ScreenCase.now),
              .init(name: "disagree", lines: [], expect: .ask([185_000, 135_000])))
    }

    @Test func aLineThatCameBackWholeAndInPartsCountsOnce() {
        let whole = TextPiece("Số tiền 185.000 VND", x: 0.05, y: 0.3, width: 0.9, height: 0.02)
        let part = TextPiece("185.000 VND", x: 0.6, y: 0.3, width: 0.35, height: 0.02)
        #expect(ImageText.merge([whole, part], [part]) == [whole])
    }
}

/// Compares a reading with what a made-up screen expects. Also used on the drawn screens that Vision reads.
func check(_ result: ImageReadingResult, _ screen: ScreenCase, sourceLocation: SourceLocation = #_sourceLocation) {
    let problem = mismatch(result, screen)
    #expect(problem == nil, "\(screen.name): \(problem ?? "")", sourceLocation: sourceLocation)
}

/// What differs from the expectation, or nil.
func mismatch(_ result: ImageReadingResult, _ screen: ScreenCase, comparesNames: Bool = true) -> String? {
    switch (screen.expect, result) {
    case (.nothing, .nothing), (.oneTimeCode, .oneTimeCode):
        return nil
    case (.paid(let minor, let currency, let payee, let income), .payments(let found, _)):
        guard found.count == 1, let one = found.first else { return "\(found.count) payments" }
        if one.money != Money(minor: minor, currency: currency) { return "money \(one.choices.map(\.minor))" }
        if !one.isClear { return "not clear: \(one.doubts)" }
        if (one.direction == .received) != income { return "direction \(one.direction)" }
        if comparesNames, let payee, one.payee != payee { return "payee \(one.payee ?? "none")" }
        return nil
    case (.ask(let minors), .payments(let found, _)):
        guard found.count == 1, let one = found.first, one.money == nil else { return "did not ask: \(found)" }
        return minors.allSatisfy(one.choices.map(\.minor).contains) ? nil : "choices \(one.choices.map(\.minor))"
    case (.doubt(let minor, let doubt), .payments(let found, _)):
        guard found.count == 1, let one = found.first else { return "\(found.count) payments" }
        return one.money?.minor == minor && one.doubts.contains(doubt) ? nil : "money \(one.choices.map(\.minor)), doubts \(one.doubts)"
    case (.list(let minors), .payments(let found, _)):
        return found.map { $0.money?.minor } == minors && found.allSatisfy(\.isClear) ? nil : "\(found.map { ($0.money?.minor, $0.doubts) })"
    default:
        return "\(result)"
    }
}
