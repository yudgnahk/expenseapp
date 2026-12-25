import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Typing, editing and categories. Every shop and amount is made up.
@Suite struct EntryTests {
    private let store: TransactionStore
    init() throws { store = TransactionStore(database: try .inMemory()) }

    private func vnd(_ amount: Int64) -> Money { Money(minor: amount, currency: .vnd) }

    private func category(_ key: String) async throws -> UUID {
        try #require(try await store.categories().first { $0.systemKey == key }?.id)
    }

    private func add(_ merchant: String?, _ amount: Int64 = 45_000, needsReview: Bool = false) async throws -> TransactionRecord {
        let t = TransactionRecord(money: vnd(amount), merchant: merchant, source: .notification,
                                  needsReview: needsReview, sourceApp: "Bank A")
        try await store.add([t])
        return t
    }

    private func reload(_ t: TransactionRecord) async throws -> TransactionRecord {
        try #require(try await store.recent().first { $0.id == t.id })
    }

    private func setCategory(_ id: UUID?, on t: TransactionRecord, remember: Bool = true) async throws {
        let original = try #require(TransactionDraft(t))
        var draft = original
        draft.categoryId = id
        #expect(try await store.edit(t.id, from: original, to: draft, rememberCategory: remember))
    }

    @Test func aTypedEntryIsSavedWithItsFields() async throws {
        let food = try await category("food")
        var draft = TransactionDraft(currency: .vnd)
        #expect(draft.newRecord() == nil)
        draft.amount.press(.digit(5))
        draft.amount.press(.thousand)
        draft.categoryId = food
        draft.note = "  ăn sáng "
        let record = try #require(draft.newRecord())
        try await store.add([record])
        let saved = try await reload(record)
        #expect(saved.money == vnd(5_000))
        #expect(saved.categoryId == food)
        #expect(saved.note == "ăn sáng")
        #expect(saved.merchant == nil)
        #expect(saved.source == .manual)
    }

    @Test func changingTheKindClearsTheCategory() async throws {
        var draft = TransactionDraft(currency: .vnd)
        draft.categoryId = try await category("food")
        draft.setKind(.expense)
        #expect(draft.categoryId != nil)
        draft.setKind(.income)
        #expect(draft.categoryId == nil)
    }

    @Test func anEditKeepsWhatArrivedMeanwhile() async throws {
        let t = try await add(nil, needsReview: true)
        let original = try #require(TransactionDraft(t))
        // Apple Pay names the shop while the edit screen is open.
        var background = t
        background.merchant = "Quan Pho Mau"
        try await store.update(background)

        var draft = original
        draft.note = "ăn trưa"
        #expect(draft.hasChanges(from: original))
        try await store.edit(t.id, from: original, to: draft)
        let saved = try await reload(t)
        #expect(saved.merchant == "Quan Pho Mau")
        #expect(saved.note == "ăn trưa")
        #expect(saved.needsReview == false)
        #expect(saved.version == 3)
        #expect(saved.source == .notification)
    }

    @Test func aDeletedEntryIsNotBroughtBack() async throws {
        let t = try await add("Quan Pho Mau")
        let draft = try #require(TransactionDraft(t))
        try await store.softDelete(id: t.id)
        #expect(try await store.edit(t.id, from: draft, to: draft) == false)
        #expect(try await store.recent().isEmpty)
    }

    @Test func aPossibleDuplicateStaysOpenAfterAnEdit() async throws {
        let first = try await add("Quan Pho Mau")
        var second = TransactionRecord(money: vnd(45_000), source: .applepay, needsReview: true)
        second.possibleDuplicateOfId = first.id
        try await store.add([second])
        let draft = try #require(TransactionDraft(second))
        try await store.edit(second.id, from: draft, to: draft)
        #expect(try await reload(second).needsReview)
    }

    @Test func aCategoryIsRememberedForTheShop() async throws {
        let coffee = try await category("coffee"), food = try await category("food")
        let earlier = try await add("TIEM CA PHE MAU 12 HCM VNM")
        let sorted = try await add("Tiệm Cà Phê Mẫu")
        try await setCategory(food, on: sorted, remember: false)
        let other = try await add("Nha Sach Mau")
        let edited = try await add("Tiệm Cà Phê Mẫu")
        try await setCategory(coffee, on: edited)

        #expect(try await reload(earlier).categoryId == coffee)
        #expect(try await reload(sorted).categoryId == food, "a category the user set stays")
        #expect(try await reload(other).categoryId == nil)
        let remembered = try await store.database.writer.write { db in
            [try MerchantRules.category(for: "tiem ca phe mau 99", kind: .expense, db),
             try MerchantRules.category(for: "tiem ca phe mau 99", kind: .income, db),
             try MerchantRules.category(for: "Nha Sach Mau", kind: .expense, db)]
        }
        #expect(remembered == [coffee, nil, nil])

        // The latest choice wins.
        try await setCategory(food, on: try await reload(edited))
        let now = try await store.database.writer.write { db in try MerchantRules.category(for: "Tiem Ca Phe Mau", kind: .expense, db) }
        #expect(now == food)
    }

    @Test func aRefundDoesNotReplaceTheCategoryOfPurchases() async throws {
        let shopping = try await category("shopping")
        let income = try #require(try await store.categories().first { $0.kind == .income }?.id)
        try await setCategory(shopping, on: try await add("Shop Mau"))

        let refund = try await add("Shop Mau")
        let original = try #require(TransactionDraft(refund))
        var draft = original
        draft.setKind(.income)
        draft.categoryId = income
        try await store.edit(refund.id, from: original, to: draft, rememberCategory: true)
        #expect(try await reload(refund).categoryId == income)
        let next = try await store.database.writer.write { db in try MerchantRules.category(for: "Shop Mau", kind: .expense, db) }
        #expect(next == shopping)
    }

    @Test func changingTheKindDropsACategoryThatArrivedMeanwhile() async throws {
        let t = try await add("Quan Pho Mau")
        let original = try #require(TransactionDraft(t))
        var background = t
        background.categoryId = try await category("food")
        try await store.update(background)
        var draft = original
        draft.setKind(.income)
        try await store.edit(t.id, from: original, to: draft)
        #expect(try await reload(t).categoryId == nil)
    }

    @Test(arguments: [
        ("HIGHLANDS COFFEE 123 HCM VNM", "highlands coffee"), ("Highlands Coffee", "highlands coffee"),
        ("GS25 Lê Lợi", "gs25 le loi"), ("7-ELEVEN 0042 HO CHI MINH", "eleven"), ("Circle K VN0123", "circle k"),
        ("Đường Đẹp", "duong dep"), ("VN", "vn"), ("1900", "1900"), ("Vietnam Airlines", "vietnam airlines"),
        ("GRAB*7XK29QF", "grab"), ("瑞幸咖啡", "瑞幸咖啡"),
    ]) func shopSpellings(text: String, pattern: String) {
        #expect(MerchantRules.pattern(for: text) == pattern)
    }

    @Test func aNameWithoutLettersHasNoPattern() {
        #expect(MerchantRules.pattern(for: " *** ") == nil)
    }

    @Test func walletsAreAddedRenamedAndDeleted() async throws {
        var cash = PaymentMethodRecord(name: "Tiền mặt", kind: .cash, currency: "VND", now: Date())
        try await store.save(cash)
        let t = TransactionRecord(money: vnd(10_000), paymentMethodId: cash.id)
        try await store.add([t])
        cash.name = "Ví"
        try await store.save(cash)
        let saved = try await store.paymentMethods()
        #expect(saved.map(\.name) == ["Ví"])
        #expect(saved.first?.version == 2)
        try await store.deletePaymentMethod(cash.id)
        #expect(try await store.paymentMethods().isEmpty)
        #expect(try await reload(t).paymentMethodId == cash.id)
    }
}
