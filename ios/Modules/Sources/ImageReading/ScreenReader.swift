import BankNotifications
import Core
import Foundation

/// A payment found in an image.
public struct ImagePayment: Sendable, Hashable, Identifiable {
    public enum Doubt: Sendable, Hashable, CaseIterable {
        /// More than one figure may be what was paid.
        case severalAmounts
        /// Failed, still in progress, or not confirmed yet.
        case notCompleted
        /// A wallet top-up or a card repayment, which is not new spending.
        case ownMoney
        /// Nothing says this is a payment, or which way the money went.
        case unsure
    }

    /// The position in the image, top to bottom.
    public var id: Int
    public var direction: NotifiedTransaction.Direction
    /// Nil when only the user can tell which of `choices` was paid.
    public var money: Money?
    /// Every figure that could be the amount, the likeliest first.
    public var choices: [Money]
    public var payee: String?
    public var note: String?
    /// The user's own card or account, never the other person's.
    public var last4: String?
    public var moment: PaymentMoment
    public var doubts: Set<Doubt>
    /// The image says that this payment went through. A bill, a cart or a paper receipt may not.
    public var isConfirmed: Bool

    public init(id: Int = 0, direction: NotifiedTransaction.Direction = .spent, money: Money?, choices: [Money] = [], payee: String? = nil,
                note: String? = nil, last4: String? = nil, moment: PaymentMoment, doubts: Set<Doubt> = [], isConfirmed: Bool = false) {
        self.id = id
        self.direction = direction
        self.money = money
        self.choices = choices
        self.payee = payee
        self.note = note
        self.last4 = last4
        self.moment = moment
        self.doubts = doubts
        self.isConfirmed = isConfirmed
    }

    /// Nothing to point out to the user, who still presses the button.
    public var isClear: Bool { money != nil && doubts.isEmpty }
    /// Safe to log without asking.
    public var isSure: Bool { isClear && isConfirmed }
}

public enum ImageReadingResult: Sendable, Hashable {
    case payments([ImagePayment], isReceipt: Bool)
    /// No amount was found.
    case nothing
    /// Shows a one-time code: nothing of it is kept.
    case oneTimeCode
}

/// Picks the payments out of the text of a screenshot or a receipt photo, with rules, on the phone.
///
/// It never guesses between figures: the paid amount needs a word, a sign or a layout that says so, and
/// otherwise the user chooses.
public struct ScreenReader: Sendable {
    public var defaultCurrency: Currency
    public var timeZone: TimeZone

    public init(defaultCurrency: Currency = .vnd, timeZone: TimeZone = .current) {
        self.defaultCurrency = defaultCurrency
        self.timeZone = timeZone
    }

    public func read(_ pieces: [TextPiece], now: Date = Date()) -> ImageReadingResult {
        var rows = ImageText.rows(pieces).filter { !Self.isStatusBar($0) }
        let everything = rows.map { $0.text.original as String }.joined(separator: "\n")
        if RuleReader.holdsOneTimeCode(IncomingNotification(body: everything, receivedAt: now)) { return .oneTimeCode }

        let finder = AmountFinder(rows, defaultCurrency: defaultCurrency)
        for i in rows.indices { 
            rows[i].amounts = finder.amounts(in: rows[i])
            rows[i].hasForeignMoney = rows[i].text.has(AmountFinder.foreignMoney)
        }
        let screen = Screen(rows: rows, dates: DateFinder(now: now, timeZone: timeZone))
        if screen.isList { return .payments(screen.list(), isReceipt: false) }
        return screen.single().map { .payments([$0], isReceipt: screen.isReceipt) } ?? .nothing
    }

    /// The phone's own clock at the top of a screenshot is not when the payment was made.
    private static func isStatusBar(_ row: Row) -> Bool {
        row.midY < 0.06 && row.text.has(#"^\W*[0-9]{1,2}:[0-9]{2}(?![0-9:])"#) && DateFinder.dates(in: row.text).isEmpty
    }
}

/// The rows of one image, with their amounts.
struct Screen {
    let rows: [Row]
    let dates: DateFinder

    struct Figure {
        var amount: Row.Amount
        var row: Int
        var role: ScreenWords.Role?
    }

    let figures: [Figure]

    init(rows: [Row], dates: DateFinder) {
        self.rows = rows
        self.dates = dates
        figures = rows.indices.flatMap { i in
            let isDayTotal = Self.isDayTotal(rows[i], dates)
            return rows[i].amounts.indices.map {
                Figure(amount: rows[i].amounts[$0], row: i, role: isDayTotal ? .other : Self.role(row: i, amount: $0, in: rows))
            }
        }
    }

    /// What the words before the amount say, or the row above when the amount stands alone under its label.
    private static func role(row i: Int, amount n: Int, in rows: [Row]) -> ScreenWords.Role? {
        let row = rows[i], amount = row.amounts[n]
        let start = n == 0 ? 0 : NSMaxRange(row.amounts[n - 1].range)
        let before = row.text.folded.substring(with: NSRange(location: start, length: max(0, amount.range.location - start)))
        if let role = ScreenWords.role(of: before) { return role }
        // "Nội dung: trả 50k còn nợ 200k": the words that open the row cover all of it.
        if n > 0, let first = Self.role(row: i, amount: 0, in: rows), first == .other || first == .extra { return .other }
        let hasWords = row.words().contains(where: \.isLetter)
        guard !hasWords, i > 0, rows[i - 1].amounts.isEmpty else { return nil }
        return ScreenWords.role(of: rows[i - 1].folded)
    }

    private func text(_ rows: some Sequence<Int>) -> NotificationText {
        NotificationText(rows.map { self.rows[$0].text.original as String }.joined(separator: "\n"))
    }

    // MARK: - One payment

    private var bestRank: Int? {
        figures.compactMap { figure in
            if case .paid(let rank) = figure.role { rank } else { nil }
        }.min()
    }

    var isReceipt: Bool { (bestRank ?? 9) <= 1 && !text(rows.indices).has(ScreenWords.transfer) }

    func single() -> ImagePayment? {
        let usable = figures.filter { (!$0.amount.isBare || $0.role != nil) && $0.amount.money.minor > 0 }
        let best = usable.filter { $0.role == bestRank.map { .paid(rank: $0) } && $0.role != nil }
        var likely = best.isEmpty ? usable.filter { $0.role == nil && !$0.amount.isBare } : best
        if best.isEmpty, likely.contains(where: { $0.amount.sign != nil }) { likely = likely.filter { $0.amount.sign != nil } }
        // The amount paid is usually the largest print; the order only matters for the choices.
        let ordered = likely.sorted {
            (rows[$0.row].height, $0.amount.money.minor) > (rows[$1.row].height * 1.05, $1.amount.money.minor)
        }
        var choices = unique(ordered.flatMap { [$0.amount.money, $0.amount.second].compactMap { $0 } })
        choices += netOfLaterDiscount(ordered.first)
        choices += otherTotals(ordered.first)
        // A plain number beside a figure that carries a currency may be anything.
        if let first = ordered.first, first.amount.isBare {
            choices += usable.filter { !$0.amount.isBare && ($0.role == nil || $0.role?.isPaid == true) }.map(\.amount.money)
        }
        choices = unique(choices)
        let isCertain = choices.count == 1
        // Unclear, or read wrong: the other figures stay within reach, but not the balance and the fee.
        choices = unique(choices + usable.filter { $0.role == nil || $0.role?.isPaid == true }.map(\.amount.money) + sumsWithLaterExtras(ordered.first))
        if choices.isEmpty { choices = unique(usable.map(\.amount.money)) }
        guard !choices.isEmpty else { return nil }

        let all = text(rows.indices)
        var doubts: Set<ImagePayment.Doubt> = []
        if !isCertain { doubts.insert(.severalAmounts) }
        if isUnfinished { doubts.insert(.notCompleted) }
        if all.has(ScreenWords.ownMoney) { doubts.insert(.ownMoney) }
        let sign = ordered.first?.amount.sign
        let (day, time) = dayAndTime
        let moment = dates.moment(day: day, time: time), isDone = all.has(ScreenWords.done)
        let isBooked = sign != nil && moment.precision == .minute
        if rows.contains(where: \.hasForeignMoney) { doubts.insert(.unsure) }
        if !isDone, !isBooked, (bestRank ?? 9) > 1 || day == nil && !isReceipt { doubts.insert(.unsure) }

        // "Hoàn tiền 2.000đ" on a purchase is cashback, not money that came in.
        let moved = text(rows.indices.filter { i in !figures.contains { $0.row == i && $0.role == .discount } })
        let received = moved.first(ScreenWords.received)?.location ?? .max, spent = moved.first(ScreenWords.spent)?.location ?? .max
        let isIncome = sign.map { $0 == "+" } ?? (received < spent)
        let payee = value(after: isIncome ? ScreenWords.payer : ScreenWords.payee) ?? (isReceipt ? shopName : nil)
        return ImagePayment(id: ordered.first?.row ?? 0, direction: isIncome ? .received : .spent, money: isCertain ? choices[0] : nil,
                            choices: choices, payee: payee, note: value(after: ScreenWords.note), last4: ownLast4,
                            moment: moment, doubts: doubts,
                            isConfirmed: (isDone || isBooked) && sumsWithLaterExtras(ordered.first).isEmpty && !looksRepeated(likely))
    }

    /// The day written with a year or beside a time comes before a shorter one, which may be a promotion's.
    private var dayAndTime: (day: CalendarDay?, time: (hour: Int, minute: Int)?) {
        let days = rows.compactMap { row -> (day: CalendarDay, isFull: Bool, row: Row)? in
            guard let found = dates.day(in: row.text) else { return nil }
            let hasYear = row.text.folded.substring(with: found.range).filter { "/-.".contains($0) }.count >= 2
            return (found.day, hasYear || !DateFinder.times(in: row.text).isEmpty, row)
        }
        let best = days.first(where: \.isFull) ?? days.first
        let time = best.flatMap { DateFinder.times(in: $0.row.text).first } ?? rows.lazy.compactMap { DateFinder.times(in: $0.text).first }.first
        return (best?.day, time.map { ($0.hour, $0.minute) })
    }

    /// "Tổng cộng 100.000 … Thanh toán thẻ 108.000", "Tổng cộng 9.000.000 … Đã thanh toán 3.000.000".
    private func otherTotals(_ total: Figure?) -> [Money] {
        guard let total, case .paid(let rank) = total.role, rank <= 1 else { return [] }
        return figures.filter {
            $0.row > total.row && $0.role == nil && !$0.amount.isBare && $0.amount.money.minor > 0
                && ($0.amount.money.minor > total.amount.money.minor || rows[$0.row].text.has(ScreenWords.settled))
        }.map(\.amount.money)
    }

    /// A tax, a fee or a tip printed after the total may be in it or come on top.
    private func sumsWithLaterExtras(_ total: Figure?) -> [Money] {
        guard let total, total.role == .paid(rank: 1) else { return [] }
        return figures.filter {
            $0.role == .extra && $0.row > total.row && $0.amount.money.minor > 0 && $0.amount.money.currency == total.amount.money.currency
        }.map { Money(minor: total.amount.money.minor + $0.amount.money.minor, currency: total.amount.money.currency) }
    }

    /// Two equal payments one after the other look like one amount shown twice.
    private func looksRepeated(_ likely: [Figure]) -> Bool {
        Set(likely.map(\.row)).count > 1 && rows.filter { $0.text.has(ScreenWords.done) }.count > 1
    }

    /// "Tổng cộng 286.000, Giảm giá 10.000" with nothing after it: 276.000 may be what was paid.
    private func netOfLaterDiscount(_ total: Figure?) -> [Money] {
        guard let total, case .paid(let rank) = total.role, rank > 0 else { return [] }
        return figures.compactMap { figure in
            let money = figure.amount.money
            guard figure.role == .discount, figure.row > total.row, money.currency == total.amount.money.currency,
                  money.minor < total.amount.money.minor else { return nil }
            return Money(minor: total.amount.money.minor - money.minor, currency: money.currency)
        }
    }

    /// The first word on how it went decides: a paid screen may end with "nếu giao dịch không thành công, gọi…".
    private var isUnfinished: Bool {
        let done = rows.firstIndex { $0.text.has(ScreenWords.done) } ?? .max
        let failed = rows.firstIndex { $0.text.has(ScreenWords.failed) && $0.text.folded.length <= 60 } ?? .max
        if failed != .max, failed <= done { return true }
        return done == .max && rows.contains { $0.parts.contains { $0.has(ScreenWords.notYet) } }
    }

    /// The value on the row of a label, or on the row below when the label stands alone.
    private func value(after label: String) -> String? {
        for i in rows.indices {
            guard let range = rows[i].text.first(#"^\W*(?:"# + label + #")(?=\s*:|\s{2}|\s*$)[\s:]*"#) else { continue }
            var found = rows[i].text.original.substring(from: NSMaxRange(range))
            if found.trimmingCharacters(in: .whitespaces).isEmpty, i + 1 < rows.count, rows[i + 1].amounts.allSatisfy(\.isBare) {
                found = rows[i + 1].text.original as String
            }
            if let value = Self.name(found) { return value }
        }
        return nil
    }

    /// Words worth keeping as a name or a note; not a lone account number.
    private static func name(_ text: String) -> String? {
        let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -:·•|,>"))
        return clean.filter(\.isLetter).count >= 2 ? String(clean.prefix(80)) : nil
    }

    private var shopName: String? {
        let top = rows.prefix(5).filter { $0.amounts.isEmpty && !$0.text.has(ScreenWords.notShop) && $0.folded.filter(\.isLetter).count >= 3 }
        return top.max { $0.height < $1.height * 1.05 }.flatMap { Self.name($0.words()) }
    }

    private var ownLast4: String? {
        for i in rows.indices {
            guard let range = rows[i].text.first(ScreenWords.ownAccount) else { continue }
            let same = NSRange(location: NSMaxRange(range), length: rows[i].text.folded.length - NSMaxRange(range))
            let digits = #"[0-9]{4}(?![0-9])(?!.*[0-9]{4})"#
            if let found = rows[i].text.matches(digits, in: same).first?.range { return rows[i].text.folded.substring(with: found) }
            if i + 1 < rows.count, let found = rows[i + 1].text.first(digits) { return rows[i + 1].text.folded.substring(with: found) }
        }
        return nil
    }

    private func unique(_ all: [Money]) -> [Money] {
        all.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    // MARK: - A history with several payments

    /// One figure for each row that shows money moving.
    private var movements: [(row: Int, amounts: [Row.Amount])] {
        rows.indices.compactMap { i in
            let here = figures.filter { 
                $0.row == i && ($0.role == nil || $0.role?.isPaid == true) && !$0.amount.isBare && $0.amount.money.minor > 0
            }.map(\.amount)
            let signed = here.filter { $0.sign != nil }
            let chosen = signed.isEmpty ? here : signed
            return chosen.isEmpty ? nil : (i, chosen)
        }
    }

    var isList: Bool {
        let signed = movements.filter { $0.amounts.contains { $0.sign != nil } }.count
        if signed >= 3 { return true }
        guard (bestRank ?? 9) > 1 else { return false }
        if signed == 2 { return true }
        let stamps = rows.filter { !DateFinder.times(in: $0.text).isEmpty || dates.day(in: $0.text) != nil }.count
        return movements.count >= 2 && stamps >= 2 && bestRank == nil
    }

    func list() -> [ImagePayment] {
        let moves = movements
        let isTimeAbove = rows.indices.first { !DateFinder.times(in: rows[$0].text).isEmpty }.map { $0 < moves[0].row } ?? false
        let namedBeside = moves.filter { name(ofRow: $0.row) != nil }.count * 2 >= moves.count
        var day: CalendarDay?
        var used = 0
        return moves.enumerated().map { n, move in
            let next = n + 1 < moves.count ? moves[n + 1].row : rows.count
            let above = used..<move.row, below = (move.row + 1)..<next
            // A row that holds only a day heads the payments under it.
            for i in above where isDayHeader(i) { day = dates.day(in: rows[i].text)?.day }
            let own = [move.row] + (isTimeAbove || !namedBeside ? Array(above) : Array(below)).filter { !isDayHeader($0) }
            used = isTimeAbove || !namedBeside ? move.row + 1 : below.first { isDayHeader($0) } ?? next
            return payment(id: move.row, amounts: move.amounts, rows: own, header: day)
        }
    }

    private func payment(id: Int, amounts: [Row.Amount], rows own: [Int], header: CalendarDay?) -> ImagePayment {
        let all = text(own.sorted())
        let day = own.lazy.compactMap { dates.day(in: rows[$0].text)?.day }.first ?? header
        let time = own.lazy.compactMap { DateFinder.times(in: rows[$0].text).first }.first
        let choices = unique(amounts.flatMap { [$0.money, $0.second].compactMap { $0 } })
        let names = own.compactMap { name(ofRow: $0) }
        var doubts: Set<ImagePayment.Doubt> = []
        if choices.count > 1 { doubts.insert(.severalAmounts) }
        if all.has(ScreenWords.failed) { doubts.insert(.notCompleted) }
        if all.has(ScreenWords.ownMoney) { doubts.insert(.ownMoney) }
        let isIncome = amounts[0].sign.map { $0 == "+" } ?? all.has(ScreenWords.received)
        return ImagePayment(id: id, direction: isIncome ? .received : .spent, money: choices.count == 1 ? choices[0] : nil, choices: choices,
                            payee: names.first, note: names.dropFirst().first,
                            moment: dates.moment(day: day, time: time.map { ($0.hour, $0.minute) }), doubts: doubts)
    }

    private func name(ofRow i: Int) -> String? {
        if rows[i].text.has(ScreenWords.failed), rows[i].text.folded.length < 20 { return nil }
        let stamps = DateFinder.times(in: rows[i].text).map(\.range) + [dates.day(in: rows[i].text)?.range].compactMap { $0 }
        if rows[i].amounts.isEmpty == false, ScreenWords.role(of: rows[i].folded) == .other { return nil }
        return Self.name(rows[i].words(without: stamps))
    }

    private func isDayHeader(_ i: Int) -> Bool {
        if Self.isDayTotal(rows[i], dates) { return true }
        guard rows[i].amounts.isEmpty || ScreenWords.role(of: rows[i].folded) == .other,
              let found = dates.day(in: rows[i].text), DateFinder.times(in: rows[i].text).isEmpty else { return false }
        let rest = NotificationText(rows[i].words(without: [found.range])).folded as String
        return rest.range(of: "^" + Self.weekday + "(?:tong|$)", options: .regularExpression) != nil
    }

    private static let weekday =
        #"\W*(?:(?:thu (?:hai|ba|tu|nam|sau|bay|[2-7])|chu nhat|ngay|(?:mon|tues|wednes|thurs|fri|satur|sun)day)\W*)*"#

    /// "Hôm nay  Tổng: 87.000đ" heads the payments of that day.
    private static func isDayTotal(_ row: Row, _ dates: DateFinder) -> Bool {
        guard !row.amounts.isEmpty, let found = dates.day(in: row.text) else { return false }
        let before = row.text.folded.substring(to: found.range.location), after = row.text.folded.substring(from: NSMaxRange(found.range))
        return before.range(of: "^" + weekday + "$", options: .regularExpression) != nil
            && after.range(of: "^" + weekday + #"(?:tong|total)\b"#, options: .regularExpression) != nil
    }
}

private extension NotificationText {
    func first(_ pattern: String) -> NSRange? { matches(pattern).first?.range }
}
