import Core
import Foundation

/// What a language model says about a notification. Every value is text copied from the
/// notification, never a number the model wrote itself, so `Grounding` can look it up again.
public struct ModelAnswer: Sendable, Hashable {
    public enum Kind: String, Sendable, CaseIterable {
        case cardStatement, spent, received, cardRepayment, promotion, notice, failedPayment, unsure
    }

    public var kind: Kind
    /// The money that moved, or the full statement balance.
    public var amount: String
    public var minimumPayment: String
    public var dueDate: String
    public var merchant: String

    public init(kind: Kind, amount: String = "", minimumPayment: String = "", dueDate: String = "", merchant: String = "") {
        self.kind = kind
        self.amount = amount
        self.minimumPayment = minimumPayment
        self.dueDate = dueDate
        self.merchant = merchant
    }
}

/// A language model that can read a notification: Apple Intelligence today, the backend later
/// for paid accounts that opt in (see `CloudReading`).
public protocol NotificationModel: Sendable {
    func answer(for notification: IncomingNotification) async throws -> ModelAnswer
}

/// The one way the app reads a notification. Rules always run; a model is asked as well where there is one.
public struct CombinedReader: Sendable {
    public var rules: RuleReader
    public var model: (any NotificationModel)?

    public init(rules: RuleReader = RuleReader(), model: (any NotificationModel)? = nil) {
        self.rules = rules
        self.model = model
    }

    public func read(_ notification: IncomingNotification) async -> NotificationReadResult {
        let byRules = rules.read(notification)
        // A one-time code is never shown to a model, and a layout we checked needs none.
        if byRules.reading == .ignored(.oneTimeCode) { return byRules }
        if case .statement = byRules.reading, !byRules.needsReview { return byRules }
        // A model that is busy, still downloading or refuses must not lose the notification.
        guard let model, let answer = try? await model.answer(for: notification) else { return byRules }
        return Grounding(rules: rules, notification: notification).combine(answer, with: byRules)
    }
}

/// Checks a model's answer against the notification, then against the rules.
struct Grounding {
    let rules: RuleReader
    let notification: IncomingNotification
    let text: NotificationText

    init(rules: RuleReader, notification: IncomingNotification) {
        self.rules = rules
        self.notification = notification
        text = NotificationText(notification.text)
    }

    func combine(_ answer: ModelAnswer, with byRules: NotificationReadResult) -> NotificationReadResult {
        let byModel = reading(from: answer)
        switch (byModel, byRules.reading) {
        case (nil, _), (.unclear?, _):
            // The model was unsure, or named something that is not in the text.
            return byRules
        case (.ignored?, .ignored), (.ignored?, .unclear):
            return .init(byModel ?? .unclear)
        case (.ignored?, _):
            // The rules saw money move and the model would drop it: let the user look.
            return .init(byRules.reading, needsReview: true)
        case (let model?, .unclear), (let model?, .ignored):
            return .init(model, needsReview: true)
        case (let model?, let rules):
            guard Self.agree(model, rules) else { return .init(.unclear) }
            return .init(Self.merge(model, into: rules), needsReview: false)
        }
    }

    /// Nil when the answer does not hold up against the text.
    func reading(from answer: ModelAnswer) -> NotificationReading? {
        switch answer.kind {
        case .promotion: return .ignored(.promotion)
        case .notice: return .ignored(.notice)
        case .failedPayment: return .ignored(.failedPayment)
        case .unsure: return .unclear
        case .cardStatement:
            let today = CalendarDay(notification.receivedAt, in: rules.timeZone)
            guard let balance = money(answer.amount, allowZero: true), let due = day(answer.dueDate, today) else { return nil }
            let statement = CardStatement(last4: text.last4(), balance: balance, minimum: money(answer.minimumPayment, allowZero: true),
                                          statementDate: nil, dueDate: due)
            return RuleReader.isPlausible(statement, receivedOn: today) ? .statement(statement) : nil
        case .cardRepayment:
            return money(answer.amount).map { .cardPayment(CardPayment(last4: text.last4(), money: $0)) }
        case .spent, .received:
            guard let money = money(answer.amount) else { return nil }
            return .transaction(NotifiedTransaction(
                direction: answer.kind == .received ? .received : .spent, money: money, merchant: merchant(answer.merchant),
                note: text.capture(Vocabulary.note), last4: text.last4(), occurredAt: rules.moment(in: text, notification)))
        }
    }

    /// The amount in the text that the snippet points at. A balance, limit or fee is not accepted.
    private func money(_ snippet: String, allowZero: Bool = false) -> Money? {
        let ranges = ranges(of: snippet)
        let hits = text.amounts(defaultCurrency: rules.defaultCurrency).filter { amount in
            (allowZero || (!amount.isSideFigure && amount.money.minor > 0))
                && ranges.contains { NSIntersectionRange($0, amount.range).length >= digits(in: amount.range) }
        }
        // A snippet that covers two different amounts does not say which one is meant.
        return Set(hits.map(\.money)).count == 1 ? hits[0].money : nil
    }

    private func digits(in range: NSRange) -> Int {
        text.folded.substring(with: range).filter(\.isNumber).count
    }

    private func day(_ snippet: String, _ today: CalendarDay) -> CalendarDay? {
        let ranges = ranges(of: snippet)
        let days = text.days(reference: today).filter { hit in ranges.contains { NSIntersectionRange($0, hit.range) == hit.range } }
        return Set(days.map(\.day)).count == 1 ? days[0].day : nil
    }

    private func merchant(_ snippet: String) -> String? {
        guard snippet.count <= 60, let range = ranges(of: snippet).first, range.length >= 2 else { return nil }
        return text.original.substring(with: range)
    }

    private func ranges(of snippet: String) -> [NSRange] {
        let folded = NotificationText(snippet.trimmingCharacters(in: .whitespacesAndNewlines)).folded as String
        guard !folded.isEmpty else { return [] }
        return text.matches(NSRegularExpression.escapedPattern(for: folded)).map(\.range)
    }

    static func agree(_ a: NotificationReading, _ b: NotificationReading) -> Bool {
        switch (a, b) {
        case (.statement(let x), .statement(let y)):
            x.balance == y.balance && x.dueDate == y.dueDate && (x.minimum == nil || y.minimum == nil || x.minimum == y.minimum)
        case (.transaction(let x), .transaction(let y)): x.money == y.money && x.direction == y.direction
        case (.cardPayment(let x), .cardPayment(let y)): x.money == y.money
        default: false
        }
    }

    private static func merge(_ model: NotificationReading, into rules: NotificationReading) -> NotificationReading {
        switch (model, rules) {
        case (.transaction(let m), .transaction(var r)):
            r.merchant = m.merchant ?? r.merchant
            return .transaction(r)
        case (.statement(let m), .statement(var r)):
            r.minimum = r.minimum ?? m.minimum
            return .statement(r)
        default: return rules
        }
    }
}
