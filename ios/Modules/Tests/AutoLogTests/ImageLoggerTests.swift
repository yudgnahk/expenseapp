import Core
import Foundation
import ImageReading
import Persistence
import Testing
@testable import AutoLog

/// Every amount, name and digit here is made up.
@Suite struct ImageLoggerTests {
    private let phone: Phone
    private let images: ImageLogger

    init() throws {
        phone = try Phone()
        images = ImageLogger(database: phone.database, timeZone: Phone.zone)
    }

    private func payment(_ amount: Int64 = 45_000, _ payee: String? = "Pho So 8", id: Int = 0, minutesAgo: Double = 0,
                         _ precision: PaymentMoment.Precision = .minute, doubts: Set<ImagePayment.Doubt> = [], card: String = "5678", isConfirmed: Bool = true) -> ImagePayment {
        let money = Money(minor: amount, currency: .vnd)
        return ImagePayment(id: id, money: money, choices: [money], payee: payee, last4: card,
                            moment: PaymentMoment(Phone.now.addingTimeInterval(-minutesAgo * 60), precision), doubts: doubts, isConfirmed: isConfirmed)
    }

    private func run(_ payments: ImagePayment...) async throws -> ImageLogger.Outcome {
        try await images.logIfClear(.payments(payments, isReceipt: false), now: Phone.now)
    }

    private func matches(_ payments: ImagePayment...) async throws -> [ImageScan.Match] {
        try await images.compare(payments, isReceipt: false, now: Phone.now).items.map(\.match)
    }

    @Test func oneClearPaymentIsLoggedOnce() async throws {
        guard case .logged(let record) = try await run(payment()) else { Issue.record("not logged"); return }
        #expect(record.merchant == "Pho So 8")
        #expect(record.source == .screenshot)
        #expect(record.cardLast4 == "5678")
        #expect(try await run(payment()) == .alreadyLogged)
        #expect(try await phone.transactions().count == 1)
    }

    @Test func aPurchaseTheBankReportedIsNotLoggedAgain() async throws {
        try await phone.notify("Thẻ *5678 chi tiêu 45.000 VND tại PHO SO 8 HCM.", app: "Bank A")
        #expect(try await run(payment(minutesAgo: 3)) == .alreadyLogged)
        #expect(try await phone.transactions().count == 1)
    }

    @Test func nothingIsSavedWhenTheUserHasToChoose() async throws {
        let doubtful: [[ImagePayment]] = [
            [payment(), payment(55_000, id: 1)],
            [payment(doubts: [.notCompleted])],
            [payment(isConfirmed: false)],
            [ImagePayment(money: nil, choices: [Money(minor: 1, currency: .vnd)], moment: PaymentMoment(Phone.now, .minute))],
        ]
        for payments in doubtful {
            guard case .choose(let scan) = try await images.logIfClear(.payments(payments, isReceipt: false), now: Phone.now) else {
                Issue.record("did not ask")
                continue
            }
            #expect(scan.items.count == payments.count)
        }
        #expect(try await images.logIfClear(.nothing) == .nothingFound)
        #expect(try await images.logIfClear(.oneTimeCode) == .oneTimeCode)
        #expect(try await phone.transactions().isEmpty)
    }

    @Test func twoEqualPurchasesAndOneLoggedLeaveOne() async throws {
        _ = try await run(payment(minutesAgo: 5))
        #expect(try await matches(payment(id: 0, minutesAgo: 5), payment(id: 1, minutesAgo: 6)) == [.logged, .new])
    }

    @Test func aLikePaymentMinutesApartIsNotHidden() async throws {
        _ = try await run(payment(minutesAgo: 8))
        // Another time on the image, or another card: the user decides, and nothing is dropped as "logged already".
        #expect(try await matches(payment()) == [.maybeLogged])
        try await phone.notify("Thẻ *5678 chi tiêu 99.000 VND tại PHO SO 8 HCM.", app: "Bank A")
        #expect(try await matches(payment(99_000, card: "1111")) == [.maybeLogged])
    }

    @Test func howSureDependsOnWhatTheImageShows() async throws {
        _ = try await run(payment())
        #expect(try await matches(payment(minutesAgo: 60, .day)) == [.logged])
        #expect(try await matches(payment(45_000, nil, minutesAgo: 60, .day)) == [.maybeLogged])
        #expect(try await matches(payment(45_000, "Tra Sua Mau", minutesAgo: 60, .day)) == [.maybeLogged])
        #expect(try await matches(payment(.init(45_000), nil, .unknown)) == [.maybeLogged])
        #expect(try await matches(payment(45_000, "Tra Sua Mau")) == [.maybeLogged])
        #expect(try await matches(payment(45_001)) == [.new])
        #expect(try await matches(payment(minutesAgo: 60 * 24)) == [.new])
    }

    @Test func aPurchaseTypedLaterTheSameDayIsPointedOut() async throws {
        try await TransactionStore(database: phone.database).add([
            TransactionRecord(money: Money(minor: 45_000, currency: .vnd), occurredAt: Phone.now, note: "pho", source: .text),
        ])
        #expect(try await matches(payment(minutesAgo: 90)) == [.maybeLogged])
        #expect(try await matches(payment(45_000, "Xang Dau Mau", minutesAgo: 90)) == [.new])
    }

    @Test func theCategoryRememberedForTheShopIsUsed() async throws {
        guard case .logged(let first) = try await run(payment()) else { Issue.record("not logged"); return }
        #expect(first.categoryId == nil)
        let food = try #require(try await phone.store.categories().first { $0.systemKey == "food" })
        let draft = try #require(TransactionDraft(first))
        var edited = draft
        edited.categoryId = food.id
        try await phone.store.edit(first.id, from: draft, to: edited, rememberCategory: true)
        guard case .logged(let next) = try await run(payment(55_000)) else { Issue.record("not logged"); return }
        #expect(next.categoryId == food.id)
    }

    @Test func picksAreSavedWithTheirSource() async throws {
        let saved = try await images.save([payment(), payment(55_000, id: 1)], isReceipt: true, now: Phone.now)
        #expect(saved == 2)
        #expect(try await phone.transactions().map(\.source) == [.receipt, .receipt])
    }
}
