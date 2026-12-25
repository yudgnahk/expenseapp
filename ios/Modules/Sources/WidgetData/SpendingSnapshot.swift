import Core
import Foundation

/// All that a widget needs to know, written by the app and read by the widget extension. The extension never opens
/// the database.
///
/// Amounts are kept per day, so "today" and "this month" turn over at midnight without the app running.
public struct SpendingSnapshot: Codable, Equatable, Sendable {
    /// A category to start an entry with.
    public struct QuickCategory: Codable, Hashable, Sendable, Identifiable {
        public let id: UUID
        /// Already in the user's language.
        public let name: String
        public let icon: String

        public init(id: UUID, name: String, icon: String) {
            self.id = id
            self.name = name
            self.icon = icon
        }
    }

    public struct Day: Equatable, Sendable, Identifiable {
        public let date: Date
        public let minor: Int64
        public var id: Date { date }
    }

    public let currency: Currency
    /// Minor units spent on each local day, by `dayKey`. Nil when the user hides amounts: they are then not written at all.
    public let days: [Int: Int64]?
    public let categories: [QuickCategory]

    public init(currency: Currency, days: [Int: Int64]?, categories: [QuickCategory]) {
        self.currency = currency
        self.days = days
        self.categories = categories
    }

    /// Nil when amounts are hidden.
    public func today(at now: Date, calendar: Calendar = .local) -> Money? {
        days.map { Money(minor: $0[Self.dayKey(now, calendar)] ?? 0, currency: currency) }
    }

    /// Nil when amounts are hidden.
    public func month(at now: Date, calendar: Calendar = .local) -> Money? {
        let month = Self.dayKey(now, calendar) / 100
        return days.map { days in
            Money(minor: days.filter { $0.key / 100 == month }.values.reduce(0, Self.sum), currency: currency)
        }
    }

    /// The last days, today at the end. Nil when amounts are hidden.
    public func lastDays(_ count: Int, at now: Date, calendar: Calendar = .local) -> [Day]? {
        days.map { days in
            (0..<count).reversed().compactMap { back in
                calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now)).map {
                    Day(date: $0, minor: days[Self.dayKey($0, calendar)] ?? 0)
                }
            }
        }
    }

    /// 24 December 2026 is 20261224.
    public static func dayKey(_ date: Date, _ calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    /// An imported file may hold absurd amounts; those must not crash the app.
    public static func sum(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, isTooBig) = a.addingReportingOverflow(b)
        return isTooBig ? .max : sum
    }
}

extension Calendar {
    /// The phone's time zone with ordinary years and months, whatever calendar the phone shows.
    public static var local: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
}

/// Whether widgets show amounts. A Lock Screen is read by anyone who picks the phone up, so while the app lock is on
/// amounts stay hidden until the user says otherwise. The answers with and without the lock are kept apart: turning the
/// lock on hides them again.
public struct WidgetAmounts: Sendable {
    public init() {}

    public func areShown(lockIsOn: Bool, in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key(lockIsOn)) as? Bool ?? !lockIsOn
    }

    public func setShown(_ shown: Bool, lockIsOn: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(shown, forKey: key(lockIsOn))
    }

    private func key(_ lockIsOn: Bool) -> String { lockIsOn ? "widget.amounts.locked" : "widget.amounts" }
}
