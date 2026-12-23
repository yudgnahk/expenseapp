import Core
import Foundation

/// Reads bank notifications with rules, on any iPhone, with no network and no model.
///
/// The rules look for labels ("Due date", "Hạn thanh toán") and not for one bank's template, so a
/// new bank often works without new code. A layout that was not checked against a real notification
/// still comes back with `needsReview`. When the meaning is not clear the answer is `.unclear`,
/// never a guess.
public struct RuleReader: Sendable {
    public var timeZone: TimeZone
    public var defaultCurrency: Currency

    public init(timeZone: TimeZone = .current, defaultCurrency: Currency = .vnd) {
        self.timeZone = timeZone
        self.defaultCurrency = defaultCurrency
    }

    /// True for a notification with a one-time code. Check this before the text is stored anywhere.
    public static func holdsOneTimeCode(_ notification: IncomingNotification) -> Bool {
        let folded = NotificationText(notification.text).folded as String
        let withoutWarnings = folded.replacingOccurrences(of: Vocabulary.otpWarning, with: " ", options: .regularExpression)
        return withoutWarnings.range(of: Vocabulary.oneTimeCode, options: .regularExpression) != nil
    }

    public func read(_ notification: IncomingNotification) -> NotificationReadResult {
        if Self.holdsOneTimeCode(notification) { return .init(.ignored(.oneTimeCode)) }
        let text = NotificationText(notification.text)
        let amounts = text.amounts(defaultCurrency: defaultCurrency)
        let isSigned = amounts.contains { $0.sign != nil && !$0.isSideFigure }

        if !isSigned, text.has(Vocabulary.failed) { return .init(.ignored(.failedPayment)) }
        if let result = statement(text, amounts, notification) { return result }
        if !isSigned {
            // An ad rarely names the user's own card or account; a purchase that mentions rewards does.
            let namesAccount = text.last4() != nil || text.has(Vocabulary.account)
            let hasMoney = amounts.contains { !$0.isSideFigure }
            if text.has(Vocabulary.promotion) {
                return .init(namesAccount && hasMoney ? .unclear : .ignored(.promotion))
            }
            if text.has(Vocabulary.notice) || text.has(Vocabulary.request) {
                return .init(namesAccount && hasMoney ? .unclear : .ignored(.notice))
            }
        }
        let moved = amounts.filter { !$0.isSideFigure && $0.money.minor > 0 }
        guard !moved.isEmpty else { return .init(.ignored(.notice)) }
        return movement(text, moved, notification)
    }

    // MARK: - Statements

    private func statement(_ text: NotificationText, _ amounts: [NotificationText.Amount],
                           _ notification: IncomingNotification) -> NotificationReadResult? {
        let today = CalendarDay(notification.receivedAt, in: timeZone)
        let mentionsStatement = text.has(Vocabulary.statement)
        guard mentionsStatement || text.has(Vocabulary.creditCard) else { return nil }

        let labels = [Vocabulary.balanceLabel, Vocabulary.minimumLabel, Vocabulary.dueLabel, Vocabulary.statementDateLabel]
        let starts = labels.flatMap { text.matches($0).map(\.range.location) }
        /// From the end of a label to the next label, 60 characters at most.
        func values(after pattern: String) -> [NSRange] {
            text.matches(pattern).map { m in
                let from = NSMaxRange(m.range)
                let to = min(starts.filter { $0 >= from }.min() ?? text.folded.length, from + 60, text.folded.length)
                return NSRange(location: from, length: max(0, to - from))
            }
        }
        func amount(after pattern: String) -> Money? {
            for area in values(after: pattern) {
                if let hit = amounts.first(where: { NSLocationInRange($0.range.location, area) }) { return hit.money }
            }
            return nil
        }
        func day(after pattern: String) -> CalendarDay? {
            values(after: pattern).lazy.compactMap { text.days(in: $0, reference: today).first?.day }.first
        }

        let minimum = amount(after: Vocabulary.minimumLabel)
        guard let due = day(after: Vocabulary.dueLabel), let balance = amount(after: Vocabulary.balanceLabel) else {
            // "Your statement is ready" has nothing to remind about; a statement with money in it goes to the user.
            guard mentionsStatement else { return nil }
            return .init(amounts.isEmpty ? .ignored(.notice) : .unclear)
        }
        let statementDate = day(after: Vocabulary.statementDateLabel)
        let found = CardStatement(last4: text.last4(), balance: balance, minimum: minimum,
                                  statementDate: statementDate, dueDate: due)
        guard Self.isPlausible(found, receivedOn: today) else { return .init(.unclear) }
        return .init(.statement(found), needsReview: !ConfirmedFormat.matches(notification))
    }

    /// Catches swapped numbers and misread dates.
    static func isPlausible(_ s: CardStatement, receivedOn today: CalendarDay) -> Bool {
        if let minimum = s.minimum, minimum.currency != s.balance.currency || minimum.minor > s.balance.minor { return false }
        if let made = s.statementDate, made > s.dueDate { return false }
        return (-31...75).contains(s.dueDate.days(since: today))
    }

    // MARK: - Purchases, transfers, repayments

    private func movement(_ text: NotificationText, _ moved: [NotificationText.Amount],
                          _ notification: IncomingNotification) -> NotificationReadResult {
        let merchant = text.capture(Vocabulary.merchant)
        let last4 = text.last4()

        if merchant == nil, text.has(Vocabulary.cardPayment), text.has(Vocabulary.creditCard) {
            let payment = CardPayment(last4: last4, money: moved[0].money)
            return .init(.cardPayment(payment), needsReview: moved.count > 1)
        }

        let spentAt = text.first(Vocabulary.spent)?.location
        let receivedAt = text.first(Vocabulary.received)?.location
        let direction: NotifiedTransaction.Direction
        let amount: NotificationText.Amount
        var unsure = false
        if let signed = moved.first(where: { $0.sign != nil }) {
            amount = signed
            direction = signed.sign == "+" ? .received : .spent
        } else if spentAt != nil || receivedAt != nil {
            amount = moved[0]
            direction = (receivedAt ?? .max) < (spentAt ?? .max) ? .received : .spent
            unsure = moved.count > 1 || (spentAt != nil && receivedAt != nil)
        } else {
            return .init(.unclear)
        }
        let transaction = NotifiedTransaction(direction: direction, money: amount.money, merchant: merchant,
                                              note: text.capture(Vocabulary.note), last4: last4,
                                              occurredAt: moment(in: text, notification))
        return .init(.transaction(transaction), needsReview: unsure)
    }

    /// The time the bank wrote, when it fits the arrival time; otherwise the arrival time.
    func moment(in text: NotificationText, _ notification: IncomingNotification) -> Date {
        let received = notification.receivedAt
        let today = CalendarDay(received, in: timeZone)
        guard let m = text.matches(Vocabulary.time).first,
              let hour = Int(text.folded.substring(with: m.range(at: 1))),
              let minute = Int(text.folded.substring(with: m.range(at: 2))),
              let day = text.days(reference: today).first?.day ?? Optional(today),
              let written = day.date(hour: hour, minute: minute, in: timeZone)
        else { return received }
        // Banks round to the minute and clocks differ a little, so allow a few minutes ahead.
        return (-2 * 86_400 ... 300).contains(written.timeIntervalSince(received)) ? written : received
    }
}

extension NotificationText {
    /// Group 1 of the first match, as the bank wrote it.
    func capture(_ pattern: String) -> String? {
        guard let m = matches(pattern).first, m.range(at: 1).location != NSNotFound else { return nil }
        let found = original.substring(with: m.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: " \"'*:-"))
        return found.count >= 2 ? found : nil
    }
}

/// Layouts checked against a real notification from that bank. Everything else needs the user's look.
public enum ConfirmedFormat {
    /// `text` is matched against the folded title and body.
    static let all: [(bank: String, text: String)] = [
        ("HSBC", #"statement date .{8,12} of your hsbc credit card .{4,24}\bstatement balance: .+min payment: .+due date: "#),
    ]

    static func matches(_ notification: IncomingNotification) -> Bool {
        let text = NotificationText(notification.text)
        return all.contains { text.has("(?s)" + $0.text) }
    }

    /// Shown in the app, so users know what was checked.
    public static var banks: [String] { all.map(\.bank) }
}
