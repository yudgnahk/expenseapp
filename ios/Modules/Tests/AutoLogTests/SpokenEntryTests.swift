import Core
import Foundation
import OnDeviceParser
import Persistence
import Testing
@testable import AutoLog

@Test("What was said is saved as voice entries, on the day that was said")
func savesSpokenEntries() async throws {
    let items = try #require(SpokenTextParser.parse(
        "cà phê ba mươi lăm nghìn và hôm qua đổ xăng một trăm nghìn", defaultCurrency: .vnd))
    let store = TransactionStore(database: try .inMemory())
    try await store.add(items.map { TransactionRecord($0, now: Phone.now) })

    let saved = try await store.recent()
    #expect(saved.map(\.note) == ["cà phê", "đổ xăng"])
    #expect(saved.map(\.money.minorUnits) == [35_000, 100_000])
    #expect(saved.allSatisfy { $0.source == .voice })
    #expect(saved.first?.occurredAt == Phone.now)
    #expect(saved.last?.occurredAt == Calendar.current.date(byAdding: .day, value: -1, to: Phone.now))
}
