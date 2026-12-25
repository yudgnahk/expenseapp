import Core
import Foundation
import Persistence
import Testing
@testable import AutoLog

/// The category given once is used for what logs by itself later. Shops and amounts are made up.
@Suite struct RememberedCategoryTests {
    private let phone: Phone
    init() throws { phone = try Phone() }
    private var store: TransactionStore { TransactionStore(database: phone.database) }

    /// Logs one purchase at the shop, and gives it the coffee category.
    private func teach(_ shop: String) async throws -> UUID {
        let coffee = try #require(try await store.categories().first { $0.systemKey == "coffee" }?.id)
        try await phone.applePay("20.000 ₫", shop, after: -7_200)
        let t = try #require(try await phone.transactions().first)
        #expect(t.categoryId == nil)
        let original = try #require(TransactionDraft(t))
        var draft = original
        draft.categoryId = coffee
        try await store.edit(t.id, from: original, to: draft, rememberCategory: true)
        return coffee
    }

    @Test func applePayAndNotificationsUseIt() async throws {
        let coffee = try await teach("Tiem Ca Phe Mau")
        try await phone.applePay("45.000 ₫", "Tiem Ca Phe Mau 7", after: -3_600)
        try await phone.notify("Thẻ *5678 chi tiêu 61.000 VND tại TIEM CA PHE MAU HCM VNM.", app: "Bank A")
        let all = try await phone.transactions()
        #expect(all.map(\.categoryId) == [coffee, coffee, coffee])
    }

    @Test func aMergeFillsTheCategoryAndASplitTakesItBack() async throws {
        let coffee = try await teach("Tiem Ca Phe Mau")
        try await phone.notify("Thẻ *5678 thanh toán 45.000 VND thành công.", app: "Bank A")
        try await phone.applePay("45.000 ₫", "Tiem Ca Phe Mau", after: 30)
        var all = try await phone.transactions()
        try #require(all.count == 2)
        #expect(all[1].categoryId == coffee)

        let extra = try #require(try await phone.review.merged(into: all[1].id).first)
        try await phone.review.split(extra.id)
        all = try await phone.transactions()
        #expect(all.count == 3)
        #expect(all.filter { $0.merchant == nil }.map(\.categoryId) == [nil])
        #expect(all.filter { $0.merchant != nil }.allSatisfy { $0.categoryId == coffee })
    }

    @Test func aSplitReportGetsWhatItsShopWasGivenMeanwhile() async throws {
        try await phone.notify("Thẻ *5678 thanh toán 45.000 VND thành công.", app: "Bank A")
        try await phone.applePay("45.000 ₫", "Tiem Ca Phe Mau", after: 30)
        let joined = try #require(try await phone.transactions().first)
        let coffee = try #require(try await store.categories().first { $0.systemKey == "coffee" }?.id)
        let original = try #require(TransactionDraft(joined))
        var draft = original
        draft.categoryId = coffee
        try await store.edit(joined.id, from: original, to: draft, rememberCategory: true)

        let extra = try #require(try await phone.review.merged(into: joined.id).first)
        try await phone.review.split(extra.id)
        let all = try await phone.transactions()
        #expect(all.count == 2)
        #expect(all.first { $0.merchant != nil }?.categoryId == coffee)
    }
}
