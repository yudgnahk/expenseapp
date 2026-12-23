import Foundation

/// The place for reading unclear notifications on the backend. NOTHING IS SENT TODAY: no type in the
/// app conforms to `NotificationModel` over the network. REVIEW GATE 4 when one is added.
///
/// The owner's conditions (2026-12-23): paid accounts only, a separate switch that is off by default,
/// card and account numbers masked, one-time codes never sent, and no text kept in backend logs.
public struct CloudReading: Sendable, Equatable {
    public var isPaid: Bool
    public var hasOptedIn: Bool

    public init(isPaid: Bool = false, hasOptedIn: Bool = false) {
        self.isPaid = isPaid
        self.hasOptedIn = hasOptedIn
    }

    /// The text that may leave the phone, or nil when nothing may.
    public func outgoingText(for notification: IncomingNotification) -> String? {
        guard isPaid, hasOptedIn, !RuleReader.holdsOneTimeCode(notification) else { return nil }
        return Self.masked(notification.text)
    }

    /// Hides every run of four or more digits that is not an amount, a date or a time.
    static func masked(_ string: String) -> String {
        let text = NotificationText(string)
        let searchable = NSMutableString(string: text.folded as String)
        let reference = CalendarDay(Date(), in: .gmt)
        for range in text.amounts().map(\.range) + text.days(reference: reference).map(\.range) {
            searchable.replaceCharacters(in: range, with: String(repeating: "\n", count: range.length))
        }
        let result = NSMutableString(string: text.original as String)
        let numbers = NotificationText(searchable as String).matches(#"[0-9x*•#]{0,16}[0-9]{4,}(?:[ .\-][0-9]{2,})*"#)
        for m in numbers {
            result.replaceCharacters(in: m.range, with: String(repeating: "•", count: m.range.length))
        }
        return result as String
    }
}
