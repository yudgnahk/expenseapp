import Core
import Foundation
import Persistence
import Testing
@testable import Spikes

/// Spikes 1 and 2: what the intents do with the values an automation passes.
@Suite struct AutomationRecorderTests {
    @Test(arguments: [
        // Made-up texts in the shapes bank apps and Wallet use.
        ("TK 1234xxx5678 -45,000VND luc 14:02 16/12. SD: 2,345,000VND. ND: thanh toan QR", 45_000, false),
        ("Tai khoan +1.500.000 VND. So du 3.200.000 VND", 1_500_000, true),
        ("₫45,000", 45_000, false),
        ("45.000 ₫", 45_000, false),
        ("VND 45,000", 45_000, false),
    ])
    func guessesTheChangeNotTheBalance(text: String, minor: Int, income: Bool) {
        let (money, isIncome) = AutomationRecorder.guessAmount(in: text)
        #expect(money == Money(minor: Int64(minor), currency: .vnd))
        #expect(isIncome == income)
    }

    @Test func dollarAmountFromWallet() {
        #expect(AutomationRecorder.guessAmount(in: "$12.50").0 == Money(minor: 1_250, currency: .usd))
    }

    @Test func recordsRawValuesAndSavesToTheSharedDatabase() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "spike-\(UUID().uuidString)")
        let database = try AppDatabase.openShared(directory: dir)
        let log = SpikeLog(directory: dir)

        let outcome = await AutomationRecorder(log: log, database: database).record(
            .applepay, raw: ["amount": "₫45,000", "merchant": "Quán Mẫu"], amountText: "₫45,000",
            merchant: "Quán Mẫu", context: ["app_state": "background"])

        #expect(outcome.saved)
        let saved = try await TransactionStore(database: database).recent()
        #expect(saved.first?.money == Money(minor: 45_000, currency: .vnd))
        #expect(saved.first?.source == .applepay)
        #expect(saved.first?.merchant == "Quán Mẫu")

        let event = try #require(log.events(spike: "applepay").first)
        #expect(event.fields["in.amount"] == "₫45,000")
        #expect(event.fields["ctx.app_state"] == "background")
        #expect(event.fields["out.saved"] == "yes")
        #expect(log.report().contains("[applepay]"))
    }

    @Test func noAmountIsLoggedNotSaved() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "spike-\(UUID().uuidString)")
        let log = SpikeLog(directory: dir)
        let outcome = await AutomationRecorder(log: log, database: nil).record(
            .notification, raw: ["body": "Ma OTP cua ban la ..."], amountText: "Ma OTP cua ban la ...",
            merchant: nil, context: [:])
        #expect(!outcome.saved)
        #expect(log.events().first?.fields["out.error"] == "no amount found")
    }
}
