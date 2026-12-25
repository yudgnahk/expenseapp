import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Export and import. Every shop, wallet and amount is made up.
@Suite struct EntryCSVTests {
    private let hanoi = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    private let auckland = TimeZone(identifier: "Pacific/Auckland")!

    /// A Vietnamese phone: built-in categories have Vietnamese names.
    private static let vietnamese: @Sendable (CategoryRecord) -> String = { c in
        c.name ?? ["food": "Ăn uống", "coffee": "Cà phê", "salary": "Lương"][c.systemKey ?? ""] ?? c.systemKey ?? ""
    }
    private static let english: @Sendable (CategoryRecord) -> String = { $0.name ?? $0.systemKey ?? "" }

    private func makeStore() throws -> TransactionStore { TransactionStore(database: try .inMemory()) }

    private func at(_ text: String) throws -> Date { try Date(text, strategy: EntryCSV.exactTime()) }

    private func importing(_ text: String, into store: TransactionStore, isPreview: Bool = false) async throws -> CSVImportReport {
        try await store.importCSV(Data(text.utf8), isPreview: isPreview, zone: hanoi, categoryName: Self.vietnamese)
    }

    /// What must survive the trip, without the ids and dates of the phone's own bookkeeping.
    private struct Seen: Hashable {
        let id: UUID, money: Money?, kind: TransactionKind, at: Date, zone: String
        let category: String?, wallet: String?, shop: String?, note: String?
        let source: TransactionSource, app: String?, card: String?, needsReview: Bool
    }

    private func seen(_ store: TransactionStore) async throws -> Set<Seen> {
        try await store.database.writer.read { db in
            let categories = try CategoryRecord.fetchAll(db), wallets = try PaymentMethodRecord.fetchAll(db)
            return Set(try TransactionRecord.filter(Column("deleted_at") == nil && Column("merged_into_id") == nil).fetchAll(db).map { t in
                Seen(id: t.id, money: t.money, kind: t.kind, at: t.occurredAt, zone: t.timeZone,
                     category: categories.first { $0.id == t.categoryId }.map { $0.systemKey ?? $0.name ?? "" },
                     wallet: wallets.first { $0.id == t.paymentMethodId }.map { "\($0.name)|\($0.kind)|\($0.last4 ?? "-")|\($0.currency)" },
                     shop: t.merchant, note: t.note, source: t.source, app: t.sourceApp, card: t.cardLast4, needsReview: t.needsReview)
            })
        }
    }

    private func filledStore() async throws -> TransactionStore {
        let store = try makeStore()
        let now = try at("2026-12-01T00:00:00.000Z")
        let cash = PaymentMethodRecord(name: "Tiền mặt", kind: .cash, currency: "VND", now: now)
        let card = PaymentMethodRecord(name: "Thẻ; \"chính\"", kind: .card, last4: "0042", currency: "VND", now: now)
        let other = PaymentMethodRecord(name: "Thẻ; \"chính\"", kind: .card, last4: "7777", currency: "USD", now: now)
        for wallet in [cash, card, other] { try await store.save(wallet) }
        try await store.database.writer.write { db in
            try CategoryRecord(id: UUIDv7.make(), systemKey: nil, kind: .expense, name: "Thú cưng", icon: "pawprint", color: "#000000",
                               sortOrder: 99, isArchived: false, createdAt: now, updatedAt: now, deletedAt: nil, version: 1).insert(db)
        }
        let categories = try await store.categories()
        func category(_ key: String) -> UUID? { categories.first { $0.systemKey == key || $0.name == key }?.id }
        try await store.add([
            TransactionRecord(money: Money(minor: 45_000, currency: .vnd), occurredAt: try at("2026-12-24T17:30:05.123Z"),
                              timeZone: hanoi, categoryId: category("coffee"), paymentMethodId: cash.id,
                              merchant: "Quán Phố, số 5", note: "ngày lễ\nhai ly"),
            TransactionRecord(money: Money(minor: 1_205, currency: .usd), occurredAt: try at("2026-12-25T01:00:00.000Z"),
                              timeZone: auckland, categoryId: category("Thú cưng"), paymentMethodId: other.id,
                              merchant: "=1+1", note: "'-50%",
                              source: .notification, needsReview: true, sourceApp: "Bank A", cardLast4: "0042"),
            TransactionRecord(money: Money(minor: 7, currency: .nzd), occurredAt: try at("2026-04-04T14:30:00.000Z"), timeZone: auckland,
                              paymentMethodId: card.id),
            TransactionRecord(kind: .income, money: Money(minor: 20_000_000_000, currency: .vnd),
                              occurredAt: try at("2026-11-30T16:59:59.999Z"), timeZone: hanoi, categoryId: category("salary")),
            TransactionRecord(kind: .transfer, money: Money(minor: 1, currency: .vnd), occurredAt: try at("2024-02-29T00:00:00.000Z"),
                              timeZone: hanoi, note: " giữ khoảng trắng "),
        ])
        return store
    }

    // MARK: - There and back

    @Test(arguments: CSVText.Separator.allCases)
    func everythingComesBackOnANewPhone(separator: CSVText.Separator) async throws {
        let old = try await filledStore()
        let file = try await old.exportCSV(separator: separator, categoryName: Self.vietnamese)
        #expect(file.count == 5)
        // The new phone speaks another language.
        let new = try makeStore()
        let first = try await new.importCSV(file.data, isPreview: false, zone: .gmt, categoryName: Self.english)
        #expect(first.added == 5)
        #expect(first.badRows.isEmpty)
        #expect(first.newCategories == ["Thú cưng"])
        #expect(first.newWallets.count == 3)
        #expect(try await seen(new) == seen(old))

        // Once more, there and on the phone it came from: nothing changes.
        for store in [new, old] {
            let before = try await seen(store)
            let again = try await store.importCSV(file.data, isPreview: false, zone: .gmt, categoryName: Self.english)
            #expect(again == CSVImportReport(alreadyThere: 5))
            #expect(try await seen(store) == before)
        }
        #expect(try await new.paymentMethods().count == 3)
    }

    @Test func thePreviewChangesNothing() async throws {
        let file = try await filledStore().exportCSV(separator: .comma, categoryName: Self.vietnamese)
        let new = try makeStore()
        let categories = try await new.categories().count
        let preview = try await new.importCSV(file.data, isPreview: true, categoryName: Self.vietnamese)
        #expect(preview.added == 5)
        #expect(try await new.recent().isEmpty)
        #expect(try await new.paymentMethods().isEmpty)
        #expect(try await new.categories().count == categories)
        #expect(try await new.importCSV(file.data, isPreview: false, categoryName: Self.vietnamese) == preview)
    }

    @Test func deletedEntriesComeBackAndEditedOnesStay() async throws {
        let store = try makeStore()
        let a = TransactionRecord(money: Money(minor: 10_000, currency: .vnd), merchant: "A")
        let b = TransactionRecord(money: Money(minor: 20_000, currency: .vnd), merchant: "B")
        var twin = TransactionRecord(money: Money(minor: 20_000, currency: .vnd), merchant: "B, theo ngân hàng")
        twin.mergedIntoId = b.id
        try await store.add([a, b, twin])
        let file = try await store.exportCSV(separator: .comma, categoryName: Self.vietnamese)
        #expect(file.count == 2)
        try await store.softDelete(id: a.id)
        var edited = b
        edited.note = "sửa sau khi xuất"
        try await store.update(edited)
        let report = try await store.importCSV(file.data, isPreview: false, categoryName: Self.vietnamese)
        #expect(report == CSVImportReport(restored: 1, alreadyThere: 1))
        let recent = try await store.recent()
        #expect(recent.count == 2)
        #expect(recent.first { $0.id == b.id }?.note == "sửa sau khi xuất")
    }

    @Test func formulasAreMadeHarmless() async throws {
        let store = try makeStore()
        try await store.add([TransactionRecord(money: Money(minor: 1, currency: .vnd), merchant: "=HYPERLINK(\"x\")", note: "@a")])
        let data = try await store.exportCSV(separator: .comma, categoryName: Self.vietnamese).data
        let cells = try CSVText.decode(CSVText.text(from: data))[1].cells
        #expect(cells.contains("'=HYPERLINK(\"x\")"))
        #expect(cells.contains("'@a"))
    }

    // MARK: - After Excel, or written by hand

    @Test func aFileWithoutIdsCanBeImportedTwice() async throws {
        let store = try makeStore()
        let text = """
        Date;Type;Amount;Currency;Category;Wallet;Note
        25/12/2026;expense;35.000;VND;ca phe;Ví phụ;sáng
        25/12/2026;expense;35.000;VND;ca phe;Ví phụ;sáng
        01/02/2026 08:15;income;1.500.000;VND;Thưởng;;
        """
        let first = try await importing(text, into: store)
        #expect(first == CSVImportReport(added: 3, newCategories: ["Thưởng"], newWallets: ["Ví phụ"]))
        let recent = try await store.recent()
        // Two equal coffees stay two, and 25/12 shows that 01/02 is 1 February.
        #expect(recent.map(\.amountMinor) == [35_000, 35_000, 1_500_000])
        #expect(recent[2].occurredAt == (try at("2026-02-01T01:15:00.000Z")))
        let coffee = try await store.categories().first { $0.systemKey == "coffee" }?.id
        #expect(recent[0].categoryId == coffee)
        #expect(try await importing(text, into: store) == CSVImportReport(alreadyThere: 3))
        // Excel saved it again with its own dates and separators.
        let resaved = """
        date,type,amount,currency,category,wallet,note
        2026-12-25,expense,35000,VND,ca phe,Ví phụ,sáng
        2026-12-25,expense,35000,VND,ca phe,Ví phụ,sáng
        2026-02-01 8:15,income,1500000,VND,Thưởng,,
        """
        #expect(try await importing(resaved, into: store) == CSVImportReport(alreadyThere: 3))
    }

    @Test func unreadableRowsAreReportedAndTheRestIsImported() async throws {
        let store = try makeStore()
        let report = try await importing("""
        date,type,amount,currency
        2026-12-25 10:00,expense,35000,VND
        03/04/2026,expense,35000,VND
        2026-02-30,expense,35000,VND
        2026-12-25,spent,35000,VND
        2026-12-25,expense,-35000,VND
        2026-12-25,expense,1.234,USD
        2026-12-25,expense,10,XYZ
        2026-12-25
        """, into: store)
        #expect(report.added == 1)
        #expect(report.badRows.map(\.line) == [3, 4, 5, 6, 7, 8, 9])
        #expect(report.badRows.map(\.problem) == [.date, .date, .type, .amount, .amount, .currency, .type])
    }

    @Test func aChangedDateIsReadTheWayTheRestOfTheFileIs() async throws {
        let store = try makeStore()
        // No day after the 12th. The last date was moved from 4 March to 3 April, and is also 4 March the American way.
        let report = try await importing("""
        date,type,amount,currency,occurred_at
        01/03/2026,expense,1,VND,2026-03-01T12:00:00+07:00
        02/03/2026,expense,2,VND,2026-03-02T12:00:00+07:00
        05/03/2026,expense,3,VND,2026-03-05T12:00:00+07:00
        03/04/2026,expense,4,VND,2026-03-04T12:00:00+07:00
        """, into: store)
        #expect(report.added == 4)
        #expect(try await store.recent().first?.occurredAt == (try at("2026-04-03T05:00:00.000Z")))
    }

    @Test func amountsWithoutQuotesAreReported() async throws {
        let store = try makeStore()
        let report = try await importing("""
        date,type,currency,amount,note
        2026-12-25,expense,VND,35,000
        2026-12-25,expense,VND,1,500,000,phở
        2026-12-25,expense,USD,12,50
        2026-12-25,expense,VND,"35,000",phở
        """, into: store)
        #expect(report.added == 1)
        #expect(report.badRows.map(\.problem) == [.amount, .cells, .amount])
    }

    @Test func aCopiedRowIsReported() async throws {
        let store = try makeStore()
        let id = "01a2ac65-4726-767d-9623-09b86db29a18"
        let report = try await importing("""
        id,date,type,amount,currency
        \(id),2026-12-25,expense,45000,VND
        \(id),2026-12-25,expense,45000,VND
        \(id),2026-12-25,expense,99000,VND
        """, into: store)
        #expect(report == CSVImportReport(added: 1, alreadyThere: 1, badRows: [.init(line: 4, problem: .repeatedID)]))
    }

    @Test func namesThatDifferInMarksOrCurrencyStayApart() async throws {
        let old = try makeStore()
        let now = Date()
        let wallets = [("Ví Mẹ", "VND"), ("Ví Mẻ", "VND"), ("Tiền mặt", "VND"), ("Tiền mặt", "USD")].map {
            PaymentMethodRecord(name: $0.0, kind: .cash, currency: $0.1, now: now)
        }
        for wallet in wallets { try await old.save(wallet) }
        let categories = ["Bạn", "Bán"].enumerated().map { i, name in
            CategoryRecord(id: UUIDv7.make(), systemKey: nil, kind: .expense, name: name, icon: "tag", color: "#000000",
                           sortOrder: 50 + i, isArchived: false, createdAt: now, updatedAt: now, deletedAt: nil, version: 1)
        }
        try await old.database.writer.write { db in for category in categories { try category.insert(db) } }
        try await old.add(wallets.enumerated().map { i, wallet in
            TransactionRecord(money: Money(minor: 1, currency: .vnd), occurredAt: try at("2026-12-25T00:00:00.000Z"),
                              categoryId: categories[i % 2].id, paymentMethodId: wallet.id)
        })
        let new = try makeStore()
        let data = try await old.exportCSV(separator: .comma, categoryName: Self.vietnamese).data
        let report = try await new.importCSV(data, isPreview: false, categoryName: Self.vietnamese)
        #expect(report.newWallets.count == 4 && report.newCategories.count == 2)
        #expect(try await seen(new) == seen(old))
    }

    @Test func otherFilesAreRefused() async throws {
        let store = try makeStore()
        await #expect(throws: CSVImportFailure.missingColumns(["type", "amount", "currency"])) {
            try await importing("Date,Total\n1,2", into: store)
        }
        await #expect(throws: CSVImportFailure.self) { try await importing("", into: store) }
    }

    @Test(arguments: [
        ("35000", "VND", 35_000), ("35.000", "VND", 35_000), ("35,000", "VND", 35_000), ("1.500.000", "VND", 1_500_000),
        ("35000.00", "VND", 35_000), ("35.000,00", "VND", 35_000), ("35 000", "VND", 35_000),
        ("12.5", "USD", 1_250), ("12,50", "USD", 1_250), ("1,234.50", "USD", 123_450), ("1.234,5", "USD", 123_450),
        ("1,234,567", "USD", 123_456_700), ("0.07", "NZD", 7), ("12", "USD", 1_200),
        ("1.234", "USD", nil), ("35.5", "VND", nil), ("0.500", "VND", nil), ("1.23.456", "VND", nil), ("12.505", "USD", nil),
        ("1.5E+11", "VND", nil), ("0", "VND", nil), ("-5", "VND", nil), ("", "VND", nil), (",5", "USD", nil), ("5,", "USD", nil),
        ("99999999999999999999", "VND", nil), ("999999999999.99", "USD", 99_999_999_999_999), ("9000000000000000000", "VND", nil), ("1,234.567,8", "USD", nil), ("٣", "VND", nil),
    ] as [(String, String, Int64?)])
    func readsAmounts(text: String, code: String, minor: Int64?) throws {
        #expect(EntryCSV.minorUnits(text, try #require(Currency(code: code))) == minor)
    }

    @Test(arguments: [
        // Excel's rewriting of the same moment keeps the exact time.
        ("2026-12-05 00:30", "2026-12-04T17:30:05.123Z"), ("12/5/2026 0:30", "2026-12-04T17:30:05.123Z"),
        ("5/12/2026 00:30:00", "2026-12-04T17:30:05.123Z"), ("05-12-2026 12:30 SA", "2026-12-04T17:30:05.123Z"),
        ("", "2026-12-04T17:30:05.123Z"), ("12/5/2026", "2026-12-04T17:30:05.123Z"),
        // A date the user changed wins.
        ("2026-12-06 09:00", "2026-12-06T02:00:00.000Z"), ("2026-12-05 1:05 PM", "2026-12-05T06:05:00.000Z"),
        // Changed, and could be 7 June or 6 July.
        ("6/7/2026 09:00", nil), ("hôm qua", nil), ("26-12-05", nil), ("2026-13-01", nil), ("2026-12-05 25:00", nil),
    ] as [(String, String?)])
    func readsDates(text: String, expected: String?) throws {
        let exact = EntryCSV.exactMoment("2026-12-05T00:30:05.123+07:00")
        let order = EntryCSV.dayOrder(of: EntryCSV.WrittenDate(text).map { [($0, exact, hanoi)] } ?? [])
        let moment = EntryCSV.moment(date: text, exact: exact, zone: hanoi, order: order)
        #expect(moment == (try expected.map(at)))
    }

    @Test func excelDropsTheZerosOfACardNumber() {
        #expect(EntryCSV.last4("42") == "0042")
        #expect(EntryCSV.last4("1675") == "1675")
        #expect(EntryCSV.last4("") == nil)
    }
}
