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
        let text = withoutCodeAdvice(NotificationText(notification.text))
        guard text.has(Vocabulary.oneTimeCode) else { return false }
        var rest = text.maskedNumbers([Vocabulary.otherNumber])
        for amount in text.amounts() {
            rest = (rest as NSString).replacingCharacters(in: amount.range, with: String(repeating: "_", count: amount.range.length))
        }
        return rest.range(of: Vocabulary.code, options: .regularExpression) != nil
    }

    /// The text without "never share your OTP" and "approved with Smart OTP", which real transactions carry.
    private static func withoutCodeAdvice(_ text: NotificationText) -> NotificationText {
        guard text.has(Vocabulary.oneTimeCode) else { return text }
        return NotificationText([Vocabulary.otpWarning, Vocabulary.otpMethod].reduce(text.folded as String) {
            $0.replacingOccurrences(of: $1, with: " ", options: .regularExpression)
        })
    }

    /// The first amount in `text` that is not a balance, a limit or an account number.
    public func amount(in text: String) -> Money? {
        NotificationText(text).amounts(defaultCurrency: defaultCurrency).first { !$0.isSideFigure && $0.money.minor > 0 }?.money
    }

    public func read(_ notification: IncomingNotification) -> NotificationReadResult {
        if Self.holdsOneTimeCode(notification) { return .init(.ignored(.oneTimeCode)) }
        let text = NotificationText(notification.text)
        let amounts = text.amounts(defaultCurrency: defaultCurrency)
        if let result = statement(text, amounts, notification) { return result }

        var moved = amounts.filter { !$0.isSideFigure && !$0.isFee && $0.money.minor > 0 }
        if moved.isEmpty { moved = amounts.filter { $0.isFee && $0.money.minor > 0 } }
        let namesAccount = text.last4() != nil || text.has(Vocabulary.account)
        // Ads write "-50.000đ" too, so a sign counts only next to an account or a balance.
        let isSigned = (namesAccount || text.has(Vocabulary.balanceWord)) && moved.contains { $0.sign != nil }

        if !isSigned {
            // Something that may have moved the user's money is never left out without asking.
            let mayBeReal = !moved.isEmpty && (namesAccount || text.has(Vocabulary.completed))
            if text.has(Vocabulary.failed) {
                return .init(text.has(Vocabulary.received) && !moved.isEmpty ? .unclear : .ignored(.failedPayment))
            }
            if text.has(Vocabulary.promotion) { return .init(mayBeReal ? .unclear : .ignored(.promotion)) }
            if text.has(Vocabulary.notice) || text.has(Vocabulary.request)
                || Self.withoutCodeAdvice(text).has(Vocabulary.oneTimeCode) {
                return .init(mayBeReal ? .unclear : .ignored(.notice))
            }
        }
        guard !moved.isEmpty else {
            // A verb and a number, but no currency the app knows: "thanh toán 45.000", "paid HKD 120.00".
            let hasVerb = [Vocabulary.spent, Vocabulary.received, Vocabulary.generic].contains(where: text.has)
            // Balances and limits were understood; they are not the number in question.
            var rest = text.maskedNumbers([Vocabulary.otherNumber]) as NSString
            for amount in amounts {
                let blank = String(repeating: "_", count: amount.range.length)
                rest = rest.replacingCharacters(in: amount.range, with: blank) as NSString
            }
            let hasNumber = (rest as String)
                .range(of: #"(?<![0-9a-z])[0-9][0-9.,]{2,}"#, options: .regularExpression) != nil
            return .init(hasVerb && hasNumber ? .unclear : .ignored(.notice))
        }
        return movement(text, moved, isSigned: isSigned, namesAccount: namesAccount, notification)
    }

    // MARK: - Statements

    private func statement(_ text: NotificationText, _ amounts: [NotificationText.Amount],
                           _ notification: IncomingNotification) -> NotificationReadResult? {
        let today = CalendarDay(notification.receivedAt, in: timeZone)
        let mentionsStatement = text.has(Vocabulary.statement)
        // A purchase may name the debt and the due date as well; without "statement" it is a purchase.
        guard mentionsStatement || (text.has(Vocabulary.creditCard) && !text.has(Vocabulary.spent)) else { return nil }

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
        func amount(after pattern: String) -> NotificationText.Amount? {
            for area in values(after: pattern) {
                if let hit = amounts.first(where: { NSLocationInRange($0.range.location, area) }) { return hit }
            }
            return nil
        }
        func day(after pattern: String) -> CalendarDay? {
            values(after: pattern).lazy.compactMap { text.days(in: $0, reference: today).first?.day }.first
        }

        let minimum = amount(after: Vocabulary.minimumLabel)?.money
        guard let due = day(after: Vocabulary.dueLabel), let balance = amount(after: Vocabulary.balanceLabel) else {
            // "Your statement is ready" has nothing to remind about; a statement with money in it goes to the user.
            guard mentionsStatement else { return nil }
            return .init(amounts.isEmpty ? .ignored(.notice) : .unclear)
        }
        let statementDate = day(after: Vocabulary.statementDateLabel)
        // "VND-500,000" and "VND500,000CR" are money the bank owes the user.
        let afterBalance = text.folded.substring(from: NSMaxRange(balance.range))
        if balance.sign != nil || afterBalance.range(of: #"^\s?cr\b"#, options: .regularExpression) != nil { return .init(.unclear) }
        let found = CardStatement(last4: text.last4(), balance: balance.money, minimum: minimum,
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

    /// Saved without a review only when the wording leaves no doubt; with no clear verb the user is asked.
    private func movement(_ text: NotificationText, _ moved: [NotificationText.Amount], isSigned: Bool, namesAccount: Bool,
                          _ notification: IncomingNotification) -> NotificationReadResult {
        let merchant = text.capture(Vocabulary.merchant)
        // A bank may write one amount in the title and again in the body.
        let hasOneAmount = Set(moved.map(\.money)).count == 1
        if merchant == nil, text.has(Vocabulary.cardPayment), text.has(Vocabulary.creditCard) {
            let payment = CardPayment(last4: text.creditCardLast4(), money: moved[0].money)
            return .init(.cardPayment(payment), needsReview: !hasOneAmount)
        }

        let spentAt = text.first(Vocabulary.spent)?.location
        let receivedAt = text.first(Vocabulary.received)?.location
        var amount = moved[0]
        let direction: NotifiedTransaction.Direction
        let isSure: Bool
        if isSigned, let signed = moved.first(where: { $0.sign != nil }) {
            amount = signed
            direction = signed.sign == "+" ? .received : .spent
            isSure = moved.allSatisfy { $0.sign == nil || ($0.sign == signed.sign && $0.money == signed.money) }
        } else if spentAt != nil || receivedAt != nil {
            direction = (receivedAt ?? .max) < (spentAt ?? .max) ? .received : .spent
            isSure = hasOneAmount && (spentAt == nil || receivedAt == nil)
                && (namesAccount || merchant != nil || text.has(Vocabulary.user) || text.has(Vocabulary.completed))
        } else if text.has(Vocabulary.generic), text.has(Vocabulary.toUser) {
            direction = .received
            isSure = false
        } else if text.has(Vocabulary.generic), merchant != nil || namesAccount {
            direction = .spent
            isSure = hasOneAmount && merchant != nil && namesAccount
        } else {
            return .init(.unclear)
        }
        let transaction = NotifiedTransaction(direction: direction, money: amount.money, merchant: merchant,
                                              note: text.capture(Vocabulary.note), last4: text.last4(),
                                              occurredAt: moment(in: text, notification))
        return .init(.transaction(transaction), needsReview: !isSure)
    }

    /// The time the bank wrote, when it fits the arrival time; otherwise the arrival time.
    func moment(in text: NotificationText, _ notification: IncomingNotification) -> Date {
        let received = notification.receivedAt
        let today = CalendarDay(received, in: timeZone)
        guard let m = text.matches(Vocabulary.time).first,
              let written12 = Int(text.folded.substring(with: m.range(at: 1))),
              let minute = Int(text.folded.substring(with: m.range(at: 2))),
              let day = text.days(reference: today).first?.day ?? Optional(today),
              let written = day.date(hour: Self.hour(written12, m.range(at: 3), in: text), minute: minute, in: timeZone)
        else { return received }
        // Banks round to the minute and clocks differ a little, so allow a few minutes ahead.
        return (-2 * 86_400 ... 300).contains(written.timeIntervalSince(received)) ? written : received
    }

    /// "02:50 PM" and "02:50 CH" are 14:50.
    private static func hour(_ hour: Int, _ half: NSRange, in text: NotificationText) -> Int {
        guard half.location != NSNotFound, (1...12).contains(hour) else { return hour }
        let isAfternoon = ["pm", "ch"].contains(text.folded.substring(with: half))
        return hour % 12 + (isAfternoon ? 12 : 0)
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
