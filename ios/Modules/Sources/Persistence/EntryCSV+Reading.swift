import Core
import Foundation

/// What a file's cells mean. A date or an amount that could be read two ways is reported, never guessed.
extension EntryCSV {
    public enum Problem: String, Sendable, CaseIterable { 
        case date, type, amount, currency
        /// More cells than the header has columns, as when 35,000 was written without quotes.
        case cells
        /// The id of another row in the file with something else in it: a copied row.
        case repeatedID
    }

    enum DayOrder { case dayFirst, monthFirst }

    /// A date as typed, before anyone decides which number is the month.
    struct WrittenDate: Equatable {
        var year: Int
        /// In the order of the file. For 2026-12-25 that is the month, then the day.
        var first: Int, second: Int
        var isYearFirst: Bool
        /// Nil when only the day was given.
        var hour: Int?, minute = 0, second60 = 0

        init?(_ text: String) {
            let halves = text.uppercased().split(maxSplits: 1) { $0 == " " || $0 == "T" }
            guard let day = halves.first.flatMap({ Self.numbers($0) { "-/.".contains($0) } }), day.count == 3 else { return nil }
            isYearFirst = day[0].digits == 4
            guard isYearFirst || day[2].digits == 4, day.filter({ $0.digits > 2 }).count == 1 else { return nil }
            (year, first, second) = isYearFirst
                ? (day[0].value, day[1].value, day[2].value) : (day[2].value, day[0].value, day[1].value)
            guard halves.count == 2 else { return }

            var clock = halves[1].filter { !$0.isWhitespace }
            // SA and CH are Vietnamese for AM and PM.
            let half = ["AM", "PM", "SA", "CH"].first(where: clock.hasSuffix)
            if half != nil { clock.removeLast(2) }
            guard let time = Self.numbers(clock[...], { $0 == ":" }), (2...3).contains(time.count) else { return nil }
            var hour = time[0].value
            if let half {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (half == "PM" || half == "CH" ? 12 : 0)
            }
            self.hour = hour
            minute = time[1].value
            second60 = time.count == 3 ? time[2].value : 0
        }

        private static func numbers(_ text: Substring, _ isMark: (Character) -> Bool) -> [(value: Int, digits: Int)]? {
            let parts = text.split(omittingEmptySubsequences: false, whereSeparator: isMark)
            let numbers = parts.compactMap { part in
                part.allSatisfy(\.isNumber) && part.count <= 4 ? Int(part).map { (value: $0, digits: part.count) } : nil
            }
            return numbers.count == parts.count ? numbers : nil
        }

        /// Nil when there is no such day, or when the order is needed and not known.
        func components(_ order: DayOrder?) -> DateComponents? {
            guard isYearFirst || order != nil || first == second else { return nil }
            let isMonthFirst = isYearFirst || order == .monthFirst
            let parts = DateComponents(year: year, month: isMonthFirst ? first : second, day: isMonthFirst ? second : first,
                                       hour: hour ?? 12, minute: minute, second: second60)
            guard let month = parts.month, let day = parts.day, (1...12).contains(month), (1...31).contains(day),
                  (hour ?? 0) < 24, minute < 60, second60 < 60,
                  let date = EntryCSV.calendar(.gmt).date(from: parts),
                  EntryCSV.calendar(.gmt).component(.day, from: date) == day else { return nil }
            return parts
        }

        /// Whether this is `moment`, as far as it goes: to the minute, or the day alone.
        func says(_ moment: Date, _ order: DayOrder?, _ zone: TimeZone) -> Bool {
            let known = EntryCSV.calendar(zone).dateComponents([.year, .month, .day, .hour, .minute], from: moment)
            guard let parts = components(order) else { return false }
            return parts.year == known.year && parts.month == known.month && parts.day == known.day
                && (hour == nil || (parts.hour == known.hour && parts.minute == known.minute))
        }
    }

    /// Whether the file's dates start with the day. 25/12/2026 anywhere shows it, and so do rows whose exact time fits
    /// one order only. A few rows against many are dates the user changed.
    static func dayOrder(of rows: [(date: WrittenDate, exact: Date?, zone: TimeZone)]) -> DayOrder? {
        let rows = rows.filter { !$0.date.isYearFirst }
        switch (rows.contains { $0.date.first > 12 }, rows.contains { $0.date.second > 12 }) {
        case (true, false): return .dayFirst
        case (false, true): return .monthFirst
        case (true, true): return nil
        case (false, false): break
        }
        var days = 0, months = 0
        for row in rows where row.date.first != row.date.second {
            guard let exact = row.exact else { continue }
            if row.date.says(exact, .dayFirst, row.zone) { days += 1 }
            if row.date.says(exact, .monthFirst, row.zone) { months += 1 }
        }
        return days > 2 * months ? .dayFirst : months > 2 * days ? .monthFirst : nil
    }

    static func exactMoment(_ text: String) -> Date? {
        (try? Date(text, strategy: exactTime())) ?? (try? Date(text, strategy: exactTime(fraction: false)))
    }

    /// When the entry happened. Excel rewrites `date` in its own style, so the exact time wins as long as `date`
    /// still says the same; a `date` the user changed wins over it.
    static func moment(date text: String, exact: Date?, zone: TimeZone, order: DayOrder?) -> Date? {
        if text.isEmpty { return exact }
        guard let written = WrittenDate(text) else { return nil }
        if let exact, written.says(exact, order, zone) { return exact }
        return written.components(order).flatMap(calendar(zone).date(from:))
    }

    /// More than the keypad takes (12 digits and 2 decimals). Totals of such figures would overflow, at every launch.
    private static let largestMinor: Int64 = 100_000_000_000_000

    /// "35.000", "35,000" and "35000" dong; "12.50", "12,5" and "1,234.50" dollars.
    /// Nil for zero, for a minus sign, for "1.234" dollars, which could be either, and for an absurdly large figure.
    static func minorUnits(_ text: String, _ currency: Currency) -> Int64? {
        let text = text.filter { !$0.isWhitespace }
        guard let first = text.first, first.isASCII, first.isNumber,
              text.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." || $0 == "," }) else { return nil }
        let marks = text.filter { $0 == "." || $0 == "," }
        var whole = text, fraction = ""
        if let mark = marks.last, let at = text.lastIndex(of: mark) {
            let tail = String(text[text.index(after: at)...])
            // Two different marks, or one that is not followed by three digits: the last one is the decimal mark.
            if Set(marks).count == 2 || (marks.count == 1 && tail.count != 3) {
                (whole, fraction) = (String(text[..<at]), tail)
                guard !whole.contains(mark), !tail.isEmpty else { return nil }
            } else if marks.count == 1, currency.exponent > 0 {
                return nil
            }
        }
        let groups = whole.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
        if groups.count > 1 {
            guard groups[0].first != "0", (1...3).contains(groups[0].count),
                  groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        }
        while fraction.count > currency.exponent, fraction.last == "0" { fraction.removeLast() }
        guard fraction.count <= currency.exponent else { return nil }
        let padded = fraction + String(repeating: "0", count: currency.exponent - fraction.count)
        guard let minor = Int64(groups.joined() + padded), (1..<largestMinor).contains(minor) else { return nil }
        return minor
    }

    /// Excel drops the zeros in front of "0042".
    static func last4(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        guard text.count < 4, text.allSatisfy(\.isNumber) else { return text }
        return String(repeating: "0", count: 4 - text.count) + text
    }

    /// The same content always gives the same id, so a file without ids can be imported twice, too.
    static func stableID(_ parts: [String]) -> UUID {
        // FNV-1a. It only has to spread the user's own entries apart.
        var hash: UInt128 = 0x6c62_272e_07bb_0142_62b8_2175_6295_c58d
        for byte in parts.joined(separator: "\u{1F}").utf8 {
            hash = (hash ^ UInt128(byte)) &* 0x0000_0000_0100_0000_0000_0000_0000_013B
        }
        var bytes = withUnsafeBytes(of: hash.bigEndian, Array.init)
        bytes[6] = (bytes[6] & 0x0F) | 0x80 // version 8: made our own way
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
