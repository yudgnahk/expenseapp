import BankNotifications
import Core
import Foundation
import OnDeviceParser
import Persistence
import Testing
@testable import AutoLog

/// Every digit, amount, date and shop here is made up.
struct Phone {
    static let zone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt
    static let now = CalendarDay(year: 2027, month: 1, day: 2)?.date(hour: 15, in: zone) ?? .distantPast

    let database: AppDatabase
    let logger: AutoLogger
    var cards: CardStore { CardStore(database: database) }
    var review: ReviewStore { ReviewStore(database: database) }

    init() throws {
        database = try .inMemory()
        logger = AutoLogger(database: database, model: nil, timeZone: Self.zone)
    }

    @discardableResult
    func notify(_ body: String, app: String, after seconds: TimeInterval = 0) async throws -> InboxRecord? {
        try await logger.log(IncomingNotification(body: body, app: app, receivedAt: Self.now.addingTimeInterval(seconds)))
    }

    @discardableResult
    func applePay(_ amount: String, _ shop: String, card: String = "",
                  after seconds: TimeInterval = 0) async throws -> AutoLogger.ApplePayResult {
        try await logger.logApplePay(amount: amount, merchant: shop, card: card, at: Self.now.addingTimeInterval(seconds))
    }

    func transactions() async throws -> [TransactionRecord] {
        try await TransactionStore(database: database).recent().reversed()
    }

    func openStatements() async throws -> [OpenStatement] { try await cards.open(now: Self.now, timeZone: Self.zone) }
}

private let bank = "Bank A"
private func charge(_ amount: String, at shop: String, card: String = "5678") -> String {
    "Thẻ *\(card) chi tiêu \(amount) VND tại \(shop)."
}

@Suite struct DuplicateTests {
    @Test func applePayAndTheBankAreOnePurchase() async throws {
        let phone = try Phone()
        try await phone.applePay("45.000 ₫", "Pho So 8")
        try await phone.notify(charge("45.000", at: "PHO SO 8 HCM VNM"), app: bank, after: 40)
        let all = try await phone.transactions()
        #expect(all.count == 1)
        #expect(all.first?.merchant == "Pho So 8")
        #expect(all.first?.cardLast4 == "5678")
        #expect(all.first?.needsReview == false)
        let totals = try await TransactionStore(database: phone.database)
            .expenseTotals(from: Phone.now.addingTimeInterval(-3600), to: Phone.now.addingTimeInterval(3600))
        #expect(totals == ["VND": 45_000])
    }

    @Test func theBankMayArriveFirst() async throws {
        let phone = try Phone()
        try await phone.notify("TK xxx7788 GD: -45,000VND. SD: 1,000,000VND", app: bank)
        try await phone.applePay("45.000 ₫", "Pho So 8", after: 20)
        let all = try await phone.transactions()
        #expect(all.count == 1)
        #expect(all.first?.merchant == "Pho So 8")
    }

    @Test func aShoppingAppApplePayAndTheBankAreOnePurchase() async throws {
        let phone = try Phone()
        try await phone.notify("Đã trừ VND 97.000 vào thẻ 5678", app: "Grab")
        try await phone.applePay("97.000 ₫", "Grab", after: 5)
        try await phone.notify(charge("97.000", at: "GRAB VN"), app: bank, after: 60)
        #expect(try await phone.transactions().count == 1)
    }

    @Test func twoEqualPurchasesFromOneBankStayTwo() async throws {
        let phone = try Phone()
        try await phone.notify(charge("45.000", at: "PHO SO 8") + " Ref 111111", app: bank)
        try await phone.notify(charge("45.000", at: "PHO SO 8") + " Ref 222222", app: bank, after: 120)
        #expect(try await phone.transactions().count == 2)
    }

    @Test func twoCoffeesEachReportedTwiceAreTwoPurchases() async throws {
        let phone = try Phone()
        try await phone.applePay("45.000 ₫", "Pho So 8")
        try await phone.applePay("45.000 ₫", "Pho So 8", after: 60)
        try await phone.notify(charge("45.000", at: "PHO SO 8") + " Ref 111111", app: bank, after: 70)
        try await phone.notify(charge("45.000", at: "PHO SO 8") + " Ref 222222", app: bank, after: 80)
        #expect(try await phone.transactions().count == 2)
    }

    @Test(arguments: [
        ("other shop", "Thẻ *5678 chi tiêu 45.000 VND tại NHA SACH B", bank),
        ("other bank", "Thẻ *5678 chi tiêu 45.000 VND tại PHO SO 8", "Techcombank"),
        ("other card", "Thẻ *9012 chi tiêu 45.000 VND", "Grab"),
    ]) func mixedEvidenceIsMarkedAndNotMerged(_ name: String, _ body: String, _ app: String) async throws {
        let phone = try Phone()
        if name == "other shop" {
            try await phone.applePay("45.000 ₫", "Pho So 8")
        } else {
            try await phone.notify(charge("45.000", at: "PHO SO 8"), app: name == "other bank" ? "Vietcombank" : bank)
        }
        try await phone.notify(body, app: app, after: 60)
        let all = try await phone.transactions()
        #expect(all.count == 2, "\(name)")
        #expect(all.last?.possibleDuplicateOfId == all.first?.id, "\(name)")
        #expect(all.last?.needsReview == true)
    }

    @Test func farApartOrDifferentAmountsAreSeparate() async throws {
        let phone = try Phone()
        try await phone.applePay("45.000 ₫", "Pho So 8")
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank, after: 11 * 60)
        try await phone.notify(charge("46.000", at: "PHO SO 8"), app: bank, after: 30)
        let all = try await phone.transactions()
        #expect(all.count == 3)
        #expect(all.allSatisfy { $0.possibleDuplicateOfId == nil })
    }

    @Test func aBankClockInAnotherZoneIsMarkedAsAPossibleDuplicate() async throws {
        let phone = try Phone()
        try await phone.applePay("45.000 ₫", "Pho So 8")
        // 15:00 in Vietnam, written as 08:00.
        let row = try await phone.notify(charge("45.000", at: "PHO SO 8") + " 08:00 02/01/2027", app: bank, after: 30)
        #expect(row?.state == .done, "\(String(describing: row?.reason))")
        let all = try await phone.transactions()
        #expect(all.count == 2)
        #expect(all.contains { $0.possibleDuplicateOfId != nil })
    }

    @Test func whatTheUserTypedIsNeverMergedSilently() async throws {
        let phone = try Phone()
        try await TransactionStore(database: phone.database).add([
            TransactionRecord(money: Money(minor: 45_000, currency: .vnd), occurredAt: Phone.now, note: "phở", source: .text),
        ])
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank, after: 60)
        let all = try await phone.transactions()
        #expect(all.count == 2)
        try await phone.review.settleDuplicate(all[1].id, isSame: true)
        let after = try await phone.transactions()
        #expect(after.map(\.note) == ["phở"])
        #expect(after.first?.merchant == "PHO SO 8")
    }

    @Test func aMergeCanBeUndone() async throws {
        let phone = try Phone()
        try await phone.notify("TK xxx7788 GD: -45,000VND. SD: 1,000,000VND", app: bank)
        try await phone.applePay("45.000 ₫", "Pho So 8", after: 20)
        let main = try #require(try await phone.transactions().first)
        let extra = try #require(try await phone.review.merged(into: main.id).first)
        try await phone.review.split(extra.id)
        let all = try await phone.transactions()
        #expect(all.map(\.merchant) == [nil, "Pho So 8"])
        #expect(all.map(\.cardLast4) == ["7788", nil])
    }

    @Test func theSameNotificationTwiceIsOnePurchase() async throws {
        let phone = try Phone()
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank)
        let second = try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank, after: 2)
        #expect(second?.reason == "repeated")
        #expect(try await phone.transactions().count == 1)
    }
}

@Suite struct InboxTests {
    /// The review form fills in the amount it found, formatted for the phone's region, and reads it back.
    @Test(arguments: ["vi_VN", "en_US", "en_NZ"]) func aFormattedAmountReadsBack(_ locale: String) {
        for money in [Money(minor: 1_250_000, currency: .vnd), Money(minor: 125_050, currency: .usd)] {
            let text = money.formatted(locale: Locale(identifier: locale))
            #expect(AmountParser.findAll(in: text, defaultCurrency: money.currency).first?.money == money, "\(text)")
        }
    }

    @Test func aOneTimeCodeIsNeverStored() async throws {
        let phone = try Phone()
        #expect(try await phone.notify("482913 la ma OTP cho giao dich 500,000 VND tai SAN A", app: bank) == nil)
        let count = try await phone.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM notification_inbox") }
        #expect(count == 0)
    }

    @Test func aWronglyLeftOutExpenseCanBeRecovered() async throws {
        let phone = try Phone()
        try await phone.notify("Ưu đãi hôm nay: giảm 20%, bạn trả 80.000đ", app: "Shop")
        #expect(try await phone.transactions().isEmpty)
        let row = try #require(try await phone.review.ignored().first)
        try await phone.review.resolve(row.id, as: .transaction(NotifiedTransaction(
            direction: .spent, money: Money(minor: 80_000, currency: .vnd), occurredAt: row.receivedAt)))
        #expect(try await phone.transactions().map(\.amountMinor) == [80_000])
        #expect(try await phone.review.ignored().isEmpty)
    }

    @Test func anUnclearOneWaitsForTheUser() async throws {
        let phone = try Phone()
        try await phone.notify("TK 0011223344: 500.000 VND", app: bank)
        #expect(try await phone.transactions().isEmpty)
        let row = try #require(try await phone.review.unclear().first)
        try await phone.review.resolve(row.id, as: .ignored(.notice))
        #expect(try await phone.review.unclear().isEmpty)
        #expect(try await phone.review.ignored().first?.reason == "byUser")
    }

    @Test(arguments: [
        ("45.000 ₫", "VND", 45_000), ("₫45,000", "VND", 45_000), ("45.000", "VND", 45_000), ("$12.50", "USD", 1_250),
        ("THB 120.00", "THB", 12_000), ("SGD 1,250.00", "SGD", 125_000), ("NZ$12.50", "NZD", 1_250), ("12,50 US$", "USD", 1_250),
    ]) func readsApplePayAmounts(_ text: String, _ code: String, _ minor: Int64) {
        #expect(AutoLogger.applePayAmount(text) == Currency(code: code).map { Money(minor: minor, currency: $0) })
    }

    @Test func anApplePayAmountInAnUnknownCurrencyWaitsForTheUser() async throws {
        let phone = try Phone()
        try await phone.applePay("HK$120.00", "Shop A")
        #expect(try await phone.transactions().isEmpty)
        #expect(try await phone.review.unclear().first?.body == "HK$120.00")
    }

    @Test func runningTheShortcutByHandLogsNothing() async throws {
        let phone = try Phone()
        #expect(try await phone.applePay("", " ") == .connectionTest)
        #expect(try await phone.notify("", app: "") == nil)
        #expect(try await phone.transactions().isEmpty)
        #expect(try await phone.review.unclear().isEmpty)
    }

    @Test(arguments: [("", "Shop A", ""), ("", "", "Bank A Visa")])
    func anApplePayTapWithNoAmountWaitsForTheUser(_ amount: String, _ shop: String, _ card: String) async throws {
        let phone = try Phone()
        #expect(try await phone.applePay(amount, shop, card: card) == .needsAmount)
        #expect(try await phone.transactions().isEmpty)
        #expect(try await phone.review.unclear().map(\.app) == ["Apple Pay"])
    }

    @Test func anApplePayTapWithNoShopAsksForIt() async throws {
        let phone = try Phone()
        try await phone.applePay("45.000 ₫", "")
        let row = try #require(try await phone.transactions().first)
        #expect(row.needsReview)
        try await phone.review.confirm(row.id, merchant: " Shop A ")
        #expect(try await phone.transactions().first?.merchant == "Shop A")
        #expect(try await phone.transactions().first?.needsReview == false)
    }

    @Test func theBankFillsInTheShopApplePayLeftOut() async throws {
        let phone = try Phone()
        try await phone.applePay("45.000 ₫", "")
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank, after: 20)
        let row = try #require(try await phone.transactions().first)
        #expect(try await phone.transactions().count == 1)
        #expect(row.merchant?.hasPrefix("PHO SO 8") == true)
        #expect(!row.needsReview)
        let extra = try #require(try await phone.review.merged(into: row.id).first)
        try await phone.review.split(extra.id)
        #expect(try await phone.transactions().first { $0.id == row.id }?.needsReview == true)
    }

    @Test func equalPurchasesFromUnknownAppsAreAsked() async throws {
        let phone = try Phone()
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: "")
        try await phone.notify("Bạn đã thanh toán 45.000đ cho PHO SO 8", app: "", after: 30)
        let all = try await phone.transactions()
        #expect(all.count == 2)
        #expect(all.last?.possibleDuplicateOfId == all.first?.id)
    }

    @Test func newNotificationsAlsoDeleteOldText() async throws {
        let phone = try Phone()
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank)
        try await phone.notify(charge("46.000", at: "PHO SO 8"), app: bank, after: 31 * 86_400)
        let count = try await phone.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM notification_inbox") }
        #expect(count == 1)
    }

    @Test func workCutShortIsFinishedLater() async throws {
        let phone = try Phone()
        let row = InboxRecord(app: bank, title: "", subtitle: "", body: charge("45.000", at: "PHO SO 8"), receivedAt: Phone.now)
        try await phone.database.writer.write { try row.insert($0) }
        try await phone.logger.processPending(now: Phone.now)
        try await phone.logger.processPending(now: Phone.now)
        #expect(try await phone.transactions().count == 1)
    }

    @Test func oldTextIsDeletedAndTheTransactionStays() async throws {
        let phone = try Phone()
        try await phone.notify(charge("45.000", at: "PHO SO 8"), app: bank)
        try await phone.logger.processPending(now: Phone.now.addingTimeInterval(31 * 86_400))
        let count = try await phone.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM notification_inbox") }
        #expect(count == 0)
        #expect(try await phone.transactions().count == 1)
    }
}
