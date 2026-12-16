import Core
import Foundation
import OnDeviceParser
import Persistence

/// What spikes 1 and 2 do when a Shortcuts automation runs one of their App Intents:
/// keep the raw inputs, guess the amount, and save a transaction to the shared database.
public struct AutomationRecorder: Sendable {
    public enum Spike: String, Sendable {
        case notification, applepay
    }

    public struct Outcome: Sendable, Equatable {
        public var money: Money?
        public var isIncome: Bool
        public var saved: Bool
        public var error: String?
    }

    public let log: SpikeLog
    public let database: AppDatabase?

    public init(log: SpikeLog, database: AppDatabase?) {
        self.log = log
        self.database = database
    }

    /// - Parameters:
    ///   - raw: every value the automation passed, unchanged, by parameter name.
    ///   - amountText: where to look for the amount (Apple Pay: the amount; notification: the body).
    ///   - context: facts about how the intent ran (app state, locked or not).
    public func record(_ spike: Spike, raw: [String: String], amountText: String,
                       merchant: String?, context: [String: String]) async -> Outcome {
        let (money, isIncome) = Self.guessAmount(in: amountText)
        var outcome = Outcome(money: money, isIncome: isIncome, saved: false, error: nil)

        if let money, let database {
            let record = TransactionRecord(
                kind: isIncome ? .income : .expense, money: money,
                merchant: merchant.flatMap { $0.isEmpty ? nil : $0 },
                note: "[spike \(spike.rawValue)]",
                source: spike == .applepay ? .applepay : .notification)
            do {
                try await TransactionStore(database: database).add([record])
                outcome.saved = true
            } catch {
                outcome.error = String(describing: error)
            }
        } else if money == nil {
            outcome.error = "no amount found"
        } else {
            outcome.error = "database did not open"
        }

        var fields = raw.reduce(into: [String: String]()) { $0["in.\($1.key)"] = $1.value }
        for (key, value) in context { fields["ctx.\(key)"] = value }
        fields["out.amount"] = money.map { "\($0.minor) \($0.currency.code)" } ?? "-"
        fields["out.kind"] = isIncome ? "income" : "expense"
        fields["out.saved"] = outcome.saved ? "yes" : "no"
        if let error = outcome.error { fields["out.error"] = error }
        try? log.append(SpikeEvent(spike: spike.rawValue, fields: fields))
        return outcome
    }

    /// Bank notifications often hold two amounts: the change ("-45,000VND") and the
    /// new balance ("SD: 2,345,000VND"). Prefer one with a sign, then the first explicit one.
    public static func guessAmount(in text: String, defaultCurrency: Currency = .vnd) -> (Money?, Bool) {
        let ns = text as NSString
        let matches = AmountParser.findAll(in: text, defaultCurrency: defaultCurrency)
        func sign(of match: AmountParser.Match) -> Character? {
            var i = match.range.location - 1
            while i >= 0, let scalar = UnicodeScalar(ns.character(at: i)), scalar == " " { i -= 1 }
            guard i >= 0, let scalar = UnicodeScalar(ns.character(at: i)) else { return nil }
            let c = Character(scalar)
            return c == "-" || c == "+" || c == "−" ? c : nil
        }
        if let signed = matches.first(where: { sign(of: $0) != nil }) {
            return (signed.money, sign(of: signed) == "+")
        }
        let best = matches.first(where: \.explicit) ?? matches.first
        return (best?.money, false)
    }
}
