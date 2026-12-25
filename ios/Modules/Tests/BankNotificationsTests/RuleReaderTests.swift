import Core
import Foundation
import Testing
@testable import BankNotifications

@Suite struct RuleReaderTests {
    let reader = RuleReader(timeZone: NotificationCase.zone)

    @Test(arguments: statementCases) func readsStatements(_ c: NotificationCase) {
        #expect(summary(of: reader.read(c.notification)) == c.expected)
    }

    @Test(arguments: movementCases) func readsMoneyMoving(_ c: NotificationCase) {
        #expect(summary(of: reader.read(c.notification)) == c.expected)
    }

    @Test(arguments: ignoredCases) func leavesOutTheRest(_ c: NotificationCase) {
        #expect(summary(of: reader.read(c.notification)) == c.expected)
    }

    /// Only layouts seen in a real notification may skip the user's review.
    @Test func onlyConfirmedLayoutsSkipTheReview() {
        for c in statementCases {
            let result = reader.read(c.notification)
            guard case .statement = result.reading else { continue }
            #expect(result.needsReview == !c.confirmed, "\(c.name)")
        }
        #expect(ConfirmedFormat.banks == ["HSBC"])
    }

    @Test func usesTheTimeTheBankWrote() throws {
        let c = try #require(movementCases.first { $0.name == "Card purchase in Vietnamese" })
        guard case .transaction(let t) = reader.read(c.notification).reading else { Issue.record("not a transaction"); return }
        #expect(t.occurredAt == NotificationCase.receivedAt.addingTimeInterval(-10 * 60))
    }

    @Test(arguments: ["02:50 PM", "2:50 CH", "14:50"]) func readsAfternoonTimes(_ time: String) {
        let n = IncomingNotification(body: "Thẻ *5678 chi tiêu 20.000 VND lúc \(time) 02/01/2027", receivedAt: NotificationCase.receivedAt)
        guard case .transaction(let t) = reader.read(n).reading else { Issue.record("not a transaction"); return }
        #expect(t.occurredAt == NotificationCase.receivedAt.addingTimeInterval(-10 * 60))
    }

    @Test func suggestsTheAmountAndNotTheAccount() {
        #expect(reader.amount(in: "TK 0011223344: 500.000 VND")?.minor == 500_000)
        #expect(reader.amount(in: "THB 120.00") == Money(minor: 12_000, currency: Currency(code: "THB") ?? .vnd))
    }

    @Test func fallsBackToTheArrivalTime() {
        let old = IncomingNotification(body: "Thẻ *5678 chi tiêu 20.000 VND lúc 14:50 02/01/2020", receivedAt: NotificationCase.receivedAt)
        guard case .transaction(let t) = reader.read(old).reading else { Issue.record("not a transaction"); return }
        #expect(t.occurredAt == NotificationCase.receivedAt)
    }

    @Test func keepsTheTransferNote() {
        let n = IncomingNotification(body: "TK xxx7788 GD: -200,000VND. ND: Tien dien thang 12. SD: 1,000,000VND")
        guard case .transaction(let t) = reader.read(n).reading else { Issue.record("not a transaction"); return }
        #expect(t.note == "Tien dien thang 12")
    }

    /// The shortcut may pass the whole notification as one text instead of its parts.
    @Test func readsTheWholeNotificationAsOneText() {
        let n = IncomingNotification(whole: "Timo\nThẻ *5678 chi tiêu 20.000 VND tại PHO SO 8", title: "", subtitle: "", body: "", app: "")
        #expect(n.app == "Timo")
        guard case .transaction(let t) = reader.read(n).reading else { Issue.record("not a transaction"); return }
        #expect(t.money.minor == 20_000)
        #expect(t.last4 == "5678")
    }

    @Test func separateFieldsWinOverTheWholeText() {
        let n = IncomingNotification(whole: "Timo\nTitle\nBody", title: "Title", subtitle: "", body: "Body", app: "HSBC")
        #expect(n.text == "Title\nBody")
        #expect(n.app == "HSBC")
    }

    @Test(arguments: [
        ("HSBC Vietnam: statement", "HSBC"), ("Tài khoản 1234\nCT tới VCB", ""), ("Chuyển từ VCB tới ACB", ""), ("VIBRANT", ""),
    ]) func namesTheBankFromTheFirstLineOnly(_ text: String, _ app: String) {
        #expect(IncomingNotification(whole: text, title: "", subtitle: "", body: "", app: "").app == app)
    }

    @Test func onlyARunWithNothingInItIsAConnectionTest() {
        #expect(IncomingNotification(whole: " ", title: "", subtitle: "", body: "", app: "").isConnectionTest)
        // A real notification whose text the phone hides.
        #expect(!IncomingNotification(whole: "", title: "", subtitle: "", body: "", app: "HSBC").isConnectionTest)
    }

    @Test func missingYearRollsOverNewYear() throws {
        let december = try #require(CalendarDay(year: 2026, month: 12, day: 28))
        let days = NotificationText("den han 15/01").days(reference: december)
        #expect(days.map(\.day.description) == ["2027-01-15"])
    }

    @Test func calendarDayRejectsImpossibleDates() {
        #expect(CalendarDay(year: 2027, month: 2, day: 29) == nil)
        #expect(CalendarDay(year: 2028, month: 2, day: 29) != nil)
        #expect(CalendarDay("2027-01-15")?.description == "2027-01-15")
    }
}
