import Foundation
import Testing
@testable import BankNotifications

struct FakeModel: NotificationModel {
    var result: Result<ModelAnswer, Failure>
    struct Failure: Error {}

    init(_ answer: ModelAnswer) { result = .success(answer) }
    init() { result = .failure(Failure()) }

    func answer(for notification: IncomingNotification) async throws -> ModelAnswer { try result.get() }
}

/// What the model says is only used when the notification backs it up.
@Suite struct CombinedReaderTests {
    func read(_ body: String, _ model: FakeModel?) async -> String {
        let reader = CombinedReader(rules: RuleReader(timeZone: NotificationCase.zone), model: model)
        return summary(of: await reader.read(IncomingNotification(body: body, receivedAt: NotificationCase.receivedAt)))
    }

    let unclear = "TK 0011223344: 500.000 VND CUA HANG B"
    let purchase = "Thẻ *5678 chi tiêu 189.000 VND tại PHO SO 8. Hạn mức còn lại 41.000.000 VND"

    @Test func modelReadsWhatTheRulesCannot() async {
        let answer = ModelAnswer(kind: .spent, amount: "500.000 VND", merchant: "CUA HANG B")
        #expect(await read(unclear, FakeModel(answer)) == "spent 500000 VND - CUA HANG B ?")
    }

    @Test(arguments: ["5.000.000 VND", "", "500.001 VND"]) func rejectsAnAmountThatIsNotInTheText(_ amount: String) async {
        #expect(await read(unclear, FakeModel(ModelAnswer(kind: .spent, amount: amount))) == "unclear")
    }

    @Test func rejectsABalanceOrLimitAsTheAmount() async {
        let wrong = ModelAnswer(kind: .spent, amount: "41.000.000 VND", merchant: "PHO SO 8")
        #expect(await read(purchase, FakeModel(wrong)) == "spent 189000 VND 5678 PHO SO 8")
    }

    @Test func leavesOutAMerchantThatIsNotInTheText() async {
        let answer = ModelAnswer(kind: .spent, amount: "500.000 VND", merchant: "Somewhere Else")
        #expect(await read(unclear, FakeModel(answer)) == "spent 500000 VND - - ?")
    }

    @Test func disagreementGoesToTheUser() async {
        #expect(await read(purchase, FakeModel(ModelAnswer(kind: .received, amount: "189.000 VND"))) == "unclear")
        #expect(await read(purchase, FakeModel(ModelAnswer(kind: .promotion))) == "spent 189000 VND 5678 PHO SO 8 ?")
    }

    @Test func modelFiltersWhatTheRulesWereUnsureAbout() async {
        #expect(await read(unclear, FakeModel(ModelAnswer(kind: .promotion))) == "ignored promotion")
    }

    @Test func agreementOnAnUncheckedStatementNeedsNoReview() async {
        let body = "Sao kê thẻ tín dụng *5678. Dư nợ sao kê: 8.500.000 VND. Thanh toán tối thiểu: 425.000 VND. Hạn thanh toán: 15/01/2027."
        let right = ModelAnswer(kind: .cardStatement, amount: "8.500.000 VND", minimumPayment: "425.000 VND", dueDate: "15/01/2027")
        #expect(await read(body, FakeModel(right)) == "statement 5678 8500000 min 425000 due 2027-01-15")
        var swapped = right
        swapped.amount = "425.000 VND"
        swapped.minimumPayment = "8.500.000 VND"
        #expect(await read(body, FakeModel(swapped)) == "statement 5678 8500000 min 425000 due 2027-01-15 ?")
    }

    @Test func worksWithoutAModelAndWhenItFails() async {
        #expect(await read(purchase, nil) == "spent 189000 VND 5678 PHO SO 8")
        #expect(await read(purchase, FakeModel()) == "spent 189000 VND 5678 PHO SO 8")
    }

    @Test func neverShowsAOneTimeCodeToTheModel() async {
        let answer = ModelAnswer(kind: .spent, amount: "500.000 VND")
        #expect(await read("OTP 482913 cho GD 500.000 VND", FakeModel(answer)) == "ignored oneTimeCode")
    }
}

@Suite struct CloudReadingTests {
    let notification = IncomingNotification(body: "TK 0011223344 the 9704 1234 5678 5678: -45,000VND luc 14:50 02/01/2027. Ref 88123456")

    @Test func sendsNothingUnlessPaidAndOptedIn() {
        #expect(CloudReading().outgoingText(for: notification) == nil)
        #expect(CloudReading(isPaid: true).outgoingText(for: notification) == nil)
        #expect(CloudReading(hasOptedIn: true).outgoingText(for: notification) == nil)
        #expect(CloudReading(isPaid: true, hasOptedIn: true).outgoingText(for: notification) != nil)
    }

    @Test func masksCardsAccountsAndReferences() throws {
        let text = try #require(CloudReading(isPaid: true, hasOptedIn: true).outgoingText(for: notification))
        #expect(text == "TK •••••••••• the •••••••••••••••••••: -45,000VND luc 14:50 02/01/2027. Ref ••••••••")
    }

    @Test func neverSendsAOneTimeCode() {
        let otp = IncomingNotification(body: "Ma OTP cua ban la 482913")
        #expect(CloudReading(isPaid: true, hasOptedIn: true).outgoingText(for: otp) == nil)
    }
}
