import BankNotifications
import Core
import Foundation
import Persistence
import Testing
@testable import AutoLog

private func day(_ text: String) -> CalendarDay { CalendarDay(text) ?? CalendarDay(Phone.now, in: Phone.zone) }

/// `Phone.now` is 2027-01-02, 15:00 in Vietnam.
extension Phone {
    var recurring: RecurringStore { RecurringStore(database: database, timeZone: Self.zone) }
    var store: TransactionStore { TransactionStore(database: database) }

    func item(_ name: String = "Tiền nhà", _ minor: Int64 = 5_000_000, start: String = "2027-01-05", unit: RecurringUnit = .month,
              every: Int = 1, remind: Int? = nil) async throws -> RecurringItemRecord {
        let item = RecurringItemRecord(name: name, money: Money(minor: minor, currency: .vnd), unit: unit, every: every,
                                       startDay: start, remindDaysBefore: remind, now: Self.now)
        try await recurring.save(item, now: Self.now)
        return item
    }

    @discardableResult
    func spend(_ minor: Int64, _ note: String, on date: String) async throws -> TransactionRecord {
        let entry = TransactionRecord(money: Money(minor: minor, currency: .vnd),
                                      occurredAt: day(date).date(hour: 12, in: Self.zone) ?? Self.now, note: note, now: Self.now)
        try await store.add([entry])
        return entry
    }

    func settled() async throws -> [RecurringStatus] {
        try await recurring.settle(now: Self.now)
        return try await recurring.statuses(now: Self.now)
    }

    func total() async throws -> Int64? {
        try await store.expenseTotals(from: Self.now.addingTimeInterval(-40 * 86_400), to: Self.now.addingTimeInterval(40 * 86_400))["VND"]
    }
}

private let bank = "Bank A"
private let rentReport = "TK xxx7788 GD: -5,000,000VND. SD: 1,000,000VND. ND: CHUYEN TIEN NHA T1"

@Suite struct RecurringScheduleTests {
    private func days(_ start: String, _ unit: RecurringUnit, _ every: Int = 1, count: Int = 4) -> [String] {
        let item = RecurringItemRecord(name: "x", money: Money(minor: 1, currency: .vnd), unit: unit, every: every, startDay: start)
        guard let schedule = RecurringSchedule(item) else { return [] }
        return (0..<count).compactMap { schedule.dueDay($0)?.description }
    }

    @Test func theLastDayOfTheMonthStaysTheLastDay() {
        #expect(days("2027-01-31", .month) == ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"])
        #expect(days("2027-11-30", .month, 3) == ["2027-11-30", "2028-02-29", "2028-05-30", "2028-08-30"])
    }

    @Test func weeksAndYears() {
        #expect(days("2026-12-25", .week, 2, count: 3) == ["2026-12-25", "2027-01-08", "2027-01-22"])
        #expect(days("2028-02-29", .year, count: 5) == ["2028-02-29", "2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
    }

    @Test func theCalendarEnds() {
        #expect(days("2099-11-30", .month) == ["2099-11-30", "2099-12-30"])
        #expect(days("2099-12-30", .week) == ["2099-12-30"])
    }
}

@Suite struct RecurringTests {
    @Test func showsWhatIsLateAndWhatComesNext() async throws {
        let phone = try Phone()
        _ = try await phone.item(start: "2026-07-05")
        _ = try await phone.item("Netflix", 260_000, start: "2027-01-02")
        let all = try await phone.settled()
        // Only the last three late ones, and the nearest day first.
        #expect(all.map(\.item.name) == ["Tiền nhà", "Netflix"])
        #expect(all[0].overdue.map(\.description) == ["2026-10-05", "2026-11-05", "2026-12-05"])
        #expect(all[0].next == day("2027-01-05"))
        #expect(all[1].overdue.isEmpty)
        #expect(all[1].next == day("2027-01-02"))
    }

    @Test func aBankReportPaysForIt() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        try await phone.notify(rentReport, app: bank)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        #expect(try await phone.recurring.payments(of: rent.id).map(\.record.dueDay) == ["2027-01-05"])
        #expect(try await phone.total() == 5_000_000)
        // Again and again changes nothing.
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
    }

    @Test(arguments: [("ăn nhà hàng", 5_000_000), ("Tiền nhà", 4_900_000), ("Tiền điện", 5_000_000)])
    func anotherEntryDoesNotPayForIt(note: String, minor: Int64) async throws {
        let phone = try Phone()
        _ = try await phone.item("Tiền nhà trọ")
        try await phone.spend(minor, note, on: "2027-01-02")
        #expect(try await phone.settled().first?.next == day("2027-01-05"))
    }

    @Test func anEntryPaysForTheDayItIsNear() async throws {
        let phone = try Phone()
        let rent = try await phone.item(start: "2026-11-05")
        try await phone.spend(5_000_000, "tiền nhà", on: "2026-11-20")
        try await phone.spend(5_000_000, "tiền nhà", on: "2026-12-27")
        #expect(try await phone.settled().first?.overdue == [day("2026-12-05")])
        #expect(try await phone.recurring.payments(of: rent.id).map(\.record.dueDay) == ["2027-01-05", "2026-11-05"])
    }

    @Test func anEntryThatFitsTwoItemsIsLeftToTheUser() async throws {
        let phone = try Phone()
        let one = try await phone.item("Netflix", 260_000)
        _ = try await phone.item("Netflix", 260_000)
        let entry = try await phone.spend(260_000, "NETFLIX.COM", on: "2027-01-02")
        #expect(try await phone.settled().map(\.next) == [day("2027-01-05"), day("2027-01-05")])
        #expect(try await phone.recurring.candidates(for: one, due: day("2027-01-05"), now: Phone.now).map(\.id) == [entry.id])
        #expect(try await phone.recurring.pay(one.id, due: day("2027-01-05"), with: entry.id))
        // One entry pays once.
        #expect(try await phone.recurring.pay(one.id, due: day("2027-02-05"), with: entry.id) == false)
        #expect(try await phone.settled().map(\.next).contains(day("2027-01-05")))
    }

    @Test func aBillWithAnotherAmountIsOffered() async throws {
        let phone = try Phone()
        let bill = try await phone.item("Tiền điện", 400_000)
        let same = try await phone.spend(437_000, "EVN tien dien", on: "2027-01-01")
        try await phone.spend(35_000, "cà phê", on: "2027-01-01")
        #expect(try await phone.settled().first?.next == day("2027-01-05"))
        #expect(try await phone.recurring.candidates(for: bill, due: day("2027-01-05"), now: Phone.now).map(\.id) == [same.id])
    }

    private func markPaid(_ phone: Phone, _ item: RecurringItemRecord, from wallet: UUID? = nil) async throws -> TransactionRecord {
        let entry = TransactionRecord(money: Money(minor: item.amountMinor, currency: .vnd), occurredAt: Phone.now,
                                      paymentMethodId: wallet, note: item.name, now: Phone.now)
        #expect(try await phone.recurring.pay(item.id, due: day("2027-01-05"), logging: entry, now: Phone.now))
        return entry
    }

    @Test func markedPaidFirstThenTheBankReportsIt() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        let entry = try await markPaid(phone, rent)
        // A day later, far outside the usual ten minutes.
        try await phone.notify(rentReport, app: bank, after: 86_400)
        #expect(try await phone.transactions().map(\.id) == [entry.id])
        #expect(try await phone.total() == 5_000_000)
        // The same bank reports another one: that is a second transfer.
        try await phone.notify(rentReport, app: bank, after: 2 * 86_400)
        #expect(try await phone.total() == 10_000_000)
    }

    @Test(arguments: [TransactionSource.text, .voice, .screenshot, .receipt])
    func loggedAnotherWayFirstThenTheBankReportsIt(source: TransactionSource) async throws {
        let phone = try Phone()
        _ = try await phone.item()
        let entry = TransactionRecord(money: Money(minor: 5_000_000, currency: .vnd), occurredAt: Phone.now,
                                      note: "tiền nhà", source: source, now: Phone.now)
        try await phone.store.add([entry])
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        try await phone.notify(rentReport, app: bank, after: 86_400)
        #expect(try await phone.transactions().map(\.id) == [entry.id])
    }

    @Test func aReportThatDoesNotNameItAsksTheUser() async throws {
        let phone = try Phone()
        let entry = try await markPaid(phone, try await phone.item())
        try await phone.notify("TK xxx7788 GD: -5,000,000VND. SD: 1,000,000VND", app: bank, after: 3_600)
        let report = try #require(try await phone.transactions().first { $0.id != entry.id })
        #expect(report.possibleDuplicateOfId == entry.id)
        #expect(report.needsReview)
        try await phone.review.settleDuplicate(report.id, isSame: true)
        #expect(try await phone.total() == 5_000_000)
    }

    @Test func aPaidDayFollowsAnEntryThatIsMerged() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        let main = try await phone.spend(5_000_000, "chuyển khoản", on: "2027-01-02")
        var entry = try await markPaid(phone, rent)
        entry.mergedIntoId = main.id
        try await phone.store.update(entry)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        #expect(try await phone.recurring.payments(of: rent.id).first?.transaction?.id == main.id)
    }

    @Test func deletingTheEntryOpensTheDayAgain() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        let entry = try await markPaid(phone, rent)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        try await phone.store.softDelete(id: entry.id)
        // At once, and also after the next look.
        #expect(try await phone.recurring.statuses(now: Phone.now).first?.next == day("2027-01-05"))
        #expect(try await phone.settled().first?.next == day("2027-01-05"))
        #expect(try await phone.recurring.payments(of: rent.id).isEmpty)
        // Paying again works.
        _ = try await markPaid(phone, rent)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
    }

    @Test func theUserCanUndoAMatchAndASkip() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        try await phone.spend(5_000_000, "tiền nhà", on: "2027-01-02")
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        try await phone.recurring.reopen(rent.id, due: day("2027-01-05"))
        #expect(try await phone.settled().first?.next == day("2027-01-05"))
        try await phone.recurring.skip(rent.id, due: day("2027-01-05"))
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        // Skipping logs nothing.
        #expect(try await phone.transactions().count == 1)
    }

    @Test func aRejectedEntryIsNotPickedAgainButTheRealOneIs() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        let wrong = try await phone.spend(5_000_000, "tiền nhà cho em", on: "2026-12-30")
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        try await phone.recurring.reopen(rent.id, due: day("2027-01-05"))
        #expect(try await phone.settled().first?.next == day("2027-01-05"))
        try await phone.notify(rentReport, app: bank)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        let paid = try #require(try await phone.recurring.payments(of: rent.id).first?.transaction)
        #expect(paid.id != wrong.id)
    }

    @Test func aSkipThatIsUndoneCanStillBePaidByTheBank() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        try await phone.recurring.skip(rent.id, due: day("2027-01-05"))
        try await phone.recurring.reopen(rent.id, due: day("2027-01-05"))
        try await phone.notify(rentReport, app: bank)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
    }

    @Test func aBillPaidWeeksLateOrEarlyIsOffered() async throws {
        let phone = try Phone()
        let rent = try await phone.item(start: "2026-12-05")
        let late = try await phone.spend(5_000_000, "tiền nhà", on: "2026-12-28")
        // Taken for January, because it is nearer.
        #expect(try await phone.settled().first?.overdue == [day("2026-12-05")])
        let offered = try await phone.recurring.candidates(for: rent, due: day("2026-12-05"), now: Phone.now)
        #expect(offered.map(\.id) == [late.id])
        #expect(offered.first?.paidDay == day("2027-01-05"))
        // The user moves it back to December.
        #expect(try await phone.recurring.pay(rent.id, due: day("2026-12-05"), with: late.id, now: Phone.now))
        let status = try #require(try await phone.settled().first)
        #expect(status.overdue.isEmpty)
        #expect(status.next == day("2027-01-05"))

        let gym = try await phone.item("Gym", 700_000, start: "2027-01-20")
        let early = try await phone.spend(700_000, "chuyển khoản", on: "2027-01-02")
        #expect(try await phone.recurring.candidates(for: gym, due: day("2027-01-20"), now: Phone.now).map(\.id) == [early.id])
    }

    @Test func aFormLeftOpenDoesNotLogABillTheBankHasPaid() async throws {
        let phone = try Phone()
        let rent = try await phone.item()
        try await phone.notify(rentReport, app: bank)
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
        let entry = TransactionRecord(money: Money(minor: 5_000_000, currency: .vnd), occurredAt: Phone.now, now: Phone.now)
        #expect(try await phone.recurring.pay(rent.id, due: day("2027-01-05"), logging: entry, now: Phone.now) == false)
        #expect(try await phone.total() == 5_000_000)
    }

    @Test func anItemAddedAgainFindsItsPayment() async throws {
        let phone = try Phone()
        let old = try await phone.item()
        try await phone.notify(rentReport, app: bank)
        _ = try await phone.settled()
        try await phone.recurring.delete(old.id)
        _ = try await phone.item()
        #expect(try await phone.settled().first?.next == day("2027-02-05"))
    }

    @Test func aBetterDuplicateIsNotReplacedByABill() async throws {
        let phone = try Phone()
        let internet = try await phone.item("Internet", 200_000)
        _ = try await markPaid(phone, internet)
        let dinner = TransactionRecord(money: Money(minor: 200_000, currency: .vnd), occurredAt: Phone.now.addingTimeInterval(86_400),
                                       note: "ăn tối", source: .text, now: Phone.now.addingTimeInterval(86_400))
        try await phone.store.add([dinner])
        try await phone.notify("TK xxx7788 GD: -200,000VND. SD: 1,000,000VND", app: bank, after: 86_460)
        #expect(try await phone.transactions().compactMap(\.possibleDuplicateOfId) == [dinner.id])
    }

    @Test func aBillPaidInCashIsNotJoinedToATransfer() async throws {
        let phone = try Phone()
        let cash = PaymentMethodRecord(name: "Tiền mặt", kind: .cash, currency: "VND", now: Phone.now)
        try await phone.store.save(cash)
        let entry = try await markPaid(phone, try await phone.item(), from: cash.id)
        try await phone.notify(rentReport, app: bank, after: 86_400)
        // The app asks instead.
        #expect(try await phone.transactions().compactMap(\.possibleDuplicateOfId) == [entry.id])
    }

    @Test func aDeletedItemKeepsItsEntries() async throws {
        let phone = try Phone()
        let rent = try await phone.item(remind: 1)
        _ = try await markPaid(phone, rent)
        try await phone.recurring.delete(rent.id)
        #expect(try await phone.settled().isEmpty)
        #expect(try await phone.recurring.reminders(now: Phone.now).isEmpty)
        #expect(try await phone.total() == 5_000_000)
    }

    @Test func remindsBeforeAndOnTheDay() async throws {
        let phone = try Phone()
        let rent = try await phone.item(remind: 3)
        _ = try await phone.item("Netflix", 260_000, start: "2027-01-04")
        let plan = try await phone.recurring.reminders(now: Phone.now)
        // 2 January at 9:00 has passed.
        #expect(plan.prefix(3).map { CalendarDay($0.fireAt, in: Phone.zone).description } == ["2027-01-05", "2027-02-02", "2027-02-05"])
        #expect(plan.prefix(3).map(\.daysLeft) == [0, 3, 0])
        #expect(plan.allSatisfy { $0.item.id == rent.id })
        #expect(Set(plan.map(\.id)).count == plan.count)
        try await phone.recurring.skip(rent.id, due: day("2027-01-05"))
        #expect(try await phone.recurring.reminders(now: Phone.now).first?.daysLeft == 3)
    }

    @Test func remindsOnceWhenOnlyTheDayItself() async throws {
        let phone = try Phone()
        _ = try await phone.item(remind: 0)
        #expect(try await phone.recurring.reminders(now: Phone.now).count == RecurringReminderPlan.ahead)
    }
}
