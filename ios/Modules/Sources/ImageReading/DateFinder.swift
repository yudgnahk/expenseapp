import BankNotifications
import Foundation

/// When a payment happened, and how much of that the image shows.
public struct PaymentMoment: Sendable, Hashable {
    public enum Precision: Sendable, Hashable {
        case minute
        /// Only the day was shown.
        case day
        /// Nothing was shown, so this is the time the image was read.
        case unknown
    }

    public var date: Date
    public var precision: Precision

    public init(_ date: Date, _ precision: Precision) {
        self.date = date
        self.precision = precision
    }
}

struct DateFinder {
    var now: Date
    var timeZone: TimeZone

    private var today: CalendarDay { CalendarDay(now, in: timeZone) }

    /// Day-first dates. "12.10" and "5.50" stay amounts: a day needs a slash, a month name or a year.
    static func dates(in text: NotificationText, near day: CalendarDay? = CalendarDay(year: 2026, month: 1, day: 1))
        -> [(day: CalendarDay, range: NSRange)] {
        guard let day else { return [] }
        return text.days(reference: day).filter { found in
            let written = text.folded.substring(with: found.range)
            // "Hỗ trợ 24/7" is not 24 July.
            if written == "24/7" { return false }
            return written.contains("/") || written.contains(where: \.isLetter) || written.filter { "-.".contains($0) }.count == 2
        }
    }

    /// "09:41", "9:41:05 PM", "14h05".
    static func times(in text: NotificationText) -> [(hour: Int, minute: Int, range: NSRange)] {
        let pattern = #"(?<![0-9:])([01]?[0-9]|2[0-3])(?::([0-5][0-9])(?::[0-5][0-9])?|h([0-5][0-9]))(?:\s?(am|pm|sa|ch)\b)?(?![0-9])"#
        return text.matches(pattern).compactMap { match in
            func group(_ n: Int) -> String? {
                let range = match.range(at: n)
                return range.location == NSNotFound ? nil : text.folded.substring(with: range)
            }
            guard var hour = group(1).flatMap({ Int($0) }), let minute = (group(2) ?? group(3)).flatMap({ Int($0) }) else { return nil }
            if let half = group(4), (1...12).contains(hour) { hour = hour % 12 + (["pm", "ch"].contains(half) ? 12 : 0) }
            return (hour, minute, match.range)
        }
    }

    /// The first day in a row: a date, or "Hôm nay", "Yesterday". Days ahead and very old ones are misread.
    func day(in text: NotificationText) -> (day: CalendarDay, range: NSRange)? {
        let written = Self.dates(in: text, near: today).first { (-800...1).contains($0.day.days(since: today)) }
        if let written { return written }
        for (pattern, back) in [(#"\b(?:hom nay|today)\b"#, 0.0), (#"\b(?:hom qua|yesterday)\b"#, 1.0)] {
            if let range = text.matches(pattern).first?.range {
                return (CalendarDay(now.addingTimeInterval(-back * 86_400), in: timeZone), range)
            }
        }
        return nil
    }

    func moment(day: CalendarDay?, time: (hour: Int, minute: Int)?) -> PaymentMoment {
        guard let day else {
            // A time alone is today's, when that time has passed.
            if let time, let date = today.date(hour: time.hour, minute: time.minute, in: timeZone), date <= now.addingTimeInterval(300) {
                return PaymentMoment(date, .minute)
            }
            return PaymentMoment(now, .unknown)
        }
        if let time, let date = day.date(hour: time.hour, minute: time.minute, in: timeZone), date <= now.addingTimeInterval(86_400) {
            return PaymentMoment(date, .minute)
        }
        return PaymentMoment(min(day.date(hour: 12, in: timeZone) ?? now, now), .day)
    }
}
