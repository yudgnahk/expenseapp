import Core
import Foundation
import OnDeviceParser
import Persistence

extension TransactionRecord {
    /// An entry the user said, in the app or to Siri.
    public init(_ item: SpokenTextParser.Item, now: Date = Date()) {
        let day = Calendar.current.date(byAdding: .day, value: -item.daysAgo, to: now) ?? now
        self.init(money: item.money, occurredAt: day, note: item.description, source: .voice, now: now)
    }
}
