import BankNotifications
import Core
import Foundation
import Persistence
import Testing
@testable import AutoLog

/// Every digit, amount and date here is made up.
@Suite struct CardStatementTests {
    static let app = "HSBC Vietnam"

    static func statement(_ balance: String = "12,000,000", card: String = "X1234", due: String = "20-01-2027") -> String {
        "Statement date 28-12-2026 of your HSBC credit card \(card) "
            + "Statement balance: VND\(balance) Min payment: VND600,000 Due date: \(due)"
    }

    static func paid(_ amount: String, card: String = "X1234") -> String { "Payment received: VND \(amount) for your credit card \(card)." }

    @Test func remindsThreeTimesWithTheAmount() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        let open = try await phone.openStatements()
        #expect(open.first?.remaining == Money(minor: 12_000_000, currency: .vnd))
        #expect(open.first?.statement.needsReview == false)

        let reminders = ReminderPlan.reminders(for: open, now: Phone.now, timeZone: Phone.zone)
        #expect(reminders.map(\.daysLeft) == [3, 1, 0])
        let days = reminders.map { CalendarDay($0.fireAt, in: Phone.zone).description }
        #expect(days == ["2027-01-17", "2027-01-19", "2027-01-20"])
        let due = try #require(CalendarDay("2027-01-20")?.date(hour: 9, in: Phone.zone))
        #expect(reminders.last?.fireAt == due)
        // Late on the day before, only the due day is left.
        let late = due.addingTimeInterval(-3600 * 12)
        #expect(ReminderPlan.reminders(for: open, now: late, timeZone: Phone.zone).map(\.daysLeft) == [0])
    }

    @Test func aStatementIsNotAnExpense() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.paid("12,000,000"), app: Self.app, after: 60)
        #expect(try await phone.transactions().isEmpty)
    }

    @Test func theSameStatementTwiceIsOne() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.statement(), app: Self.app, after: 86_400)
        #expect(try await phone.openStatements().count == 1)
    }

    @Test func aCorrectedStatementReplacesTheNumbers() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.statement("11,000,000"), app: Self.app, after: 86_400)
        #expect(try await phone.openStatements().map(\.statement.balanceMinor) == [11_000_000])
    }

    @Test func twoCardsAreTwoStatements() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.statement(card: "X9012"), app: Self.app)
        #expect(try await phone.openStatements().count == 2)
    }

    @Test func partPaymentLowersTheAmountAndFullPaymentClearsIt() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.paid("2,000,000"), app: Self.app, after: 60)
        let part = try await phone.openStatements()
        #expect(part.first?.remaining?.minor == 10_000_000)
        #expect(part.first?.minimumLeft == nil)
        try await phone.notify(Self.paid("10,000,000"), app: Self.app, after: 120)
        #expect(try await phone.openStatements().isEmpty)
    }

    @Test func aRepaymentBothBanksReportCountsOnce() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify("Ban da thanh toan the tin dung so tien 6,000,000 VND", app: "Vietcombank")
        try await phone.notify(Self.paid("6,000,000"), app: Self.app, after: 86_400)
        #expect(try await phone.openStatements().first?.remaining?.minor == 6_000_000)
    }

    @Test func aFullRepaymentReportedTwiceDoesNotTouchAnotherCard() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.statement(card: "X9012"), app: Self.app)
        try await phone.notify(Self.paid("12,000,000"), app: "Vietcombank", after: 60)
        try await phone.notify(Self.paid("12,000,000"), app: Self.app, after: 120)
        #expect(try await phone.openStatements().map(\.statement.cardLast4) == ["9012"])
    }

    @Test func aRepaymentThatCouldBeEitherCardAsksTheUser() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.statement(card: "X9012"), app: Self.app)
        let row = try await phone.notify("Ban da thanh toan the tin dung so tien 12,000,000 VND", app: "Vietcombank")
        #expect(row?.state == .unclear)
        #expect(try await phone.openStatements().count == 2)
    }

    @Test func theSameBankReportingTheSameAmountTwiceAsksTheUser() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.paid("6,000,000"), app: Self.app)
        let row = try #require(try await phone.notify(Self.paid("6,000,000") + " Posted.", app: Self.app, after: 3600))
        #expect(row.state == .unclear)
        #expect(try await phone.openStatements().first?.remaining?.minor == 6_000_000)
        // The user says it was a second repayment.
        try await phone.review.resolve(row.id, as: .cardPayment(CardPayment(last4: "1234", money: Money(minor: 6_000_000, currency: .vnd))))
        #expect(try await phone.openStatements().isEmpty)
        #expect(try await phone.review.unclear().isEmpty)
    }

    @Test func aRepaymentForACardWithNoStatementAsksWhileAnotherIsOpen() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        let row = try await phone.notify(Self.paid("6,000,000", card: "X9012"), app: "Vietcombank")
        #expect(row?.state == .unclear)
        #expect(try await phone.openStatements().first?.remaining?.minor == 12_000_000)
    }

    @Test func aRepaymentWithNothingOpenIsKeptInTheList() async throws {
        let phone = try Phone()
        try await phone.notify(Self.paid("6,000,000"), app: Self.app)
        #expect(try await phone.review.ignored().first?.reason == "cardPayment")
        #expect(try await phone.transactions().isEmpty)
    }

    @Test func aRepaymentDoesNotGoToALongForgottenStatement() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement("5,000,000", due: "20-10-2026"), app: Self.app, after: -90 * 86_400)
        try await phone.notify(Self.statement(), app: Self.app)
        try await phone.notify(Self.paid("12,000,000"), app: Self.app, after: 60)
        #expect(try await phone.openStatements().isEmpty)
    }

    @Test func theUserCanMarkItPaidAndTakeItBack() async throws {
        let phone = try Phone()
        try await phone.notify(Self.statement(), app: Self.app)
        let id = try #require(try await phone.openStatements().first?.id)
        try await phone.cards.setPaid(true, id: id)
        #expect(try await phone.openStatements().isEmpty)
        try await phone.cards.setPaid(false, id: id)
        #expect(try await phone.openStatements().count == 1)
    }

    @Test func anUncheckedLayoutStillRemindsButAsksForALook() async throws {
        let phone = try Phone()
        try await phone.notify("Sao kê thẻ tín dụng *5678. Dư nợ sao kê: 8.500.000 VND. Hạn thanh toán: 15/01/2027.", app: "Bank A")
        let open = try await phone.openStatements()
        #expect(open.first?.statement.needsReview == true)
        #expect(ReminderPlan.reminders(for: open, now: Phone.now, timeZone: Phone.zone).count == 3)
    }

    @Test func nothingOwedMeansNoReminder() async throws {
        let phone = try Phone()
        let body = "Statement date 28-12-2026 of your HSBC credit card X1234 Statement balance: VND0 Min payment: VND0 Due date: 20-01-2027"
        try await phone.notify(body, app: Self.app)
        #expect(try await phone.openStatements().isEmpty)
    }

    @Test func matchesTheUsersCardByItsLastFourDigits() async throws {
        let phone = try Phone()
        let card = PaymentMethodRecord(name: "My card", kind: .card, last4: "1234", currency: "VND", now: Phone.now)
        try await phone.database.writer.write { try card.insert($0) }
        try await phone.notify(Self.statement(), app: Self.app)
        #expect(try await phone.openStatements().first?.cardName == "My card")
    }
}
