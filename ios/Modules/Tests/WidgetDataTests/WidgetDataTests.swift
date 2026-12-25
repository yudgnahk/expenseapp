import Core
import Foundation
import Testing
@testable import WidgetData

private func calendar(_ zone: String = "Asia/Ho_Chi_Minh") throws -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    return calendar
}

private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

private final class MemoryPlace: SharedPlace, @unchecked Sendable {
    var data: Data?
    var refusesWrites = false
    func read() throws -> Data? { data }
    func write(_ data: Data) throws {
        if refusesWrites { throw CocoaError(.fileWriteNoPermission) }
        self.data = data
    }
    func delete() throws { data = nil }
}

@Suite struct SpendingSnapshotTests {
    private let snapshot = SpendingSnapshot(
        currency: .vnd, days: [20_261_130: 5, 20_261_201: 10, 20_261_230: 200, 20_261_231: 3_000, 20_270_101: 40_000], categories: [])

    @Test func dayAndMonthTurnOverAtLocalMidnight() throws {
        let vietnam = try calendar()
        // 23:59 on 31 December in Vietnam, then midnight.
        let before = try date("2026-12-31T16:59:00Z"), after = try date("2026-12-31T17:00:00Z")
        #expect(snapshot.today(at: before, calendar: vietnam)?.minor == 3_000)
        #expect(snapshot.month(at: before, calendar: vietnam)?.minor == 3_210)
        #expect(snapshot.today(at: after, calendar: vietnam)?.minor == 40_000)
        #expect(snapshot.month(at: after, calendar: vietnam)?.minor == 40_000)
    }

    @Test func aDayWithoutEntriesIsZeroNotMissing() throws {
        #expect(snapshot.today(at: try date("2026-12-15T05:00:00Z"), calendar: try calendar()) == Money(minor: 0, currency: .vnd))
    }

    @Test func lastDaysEndTodayAndCrossMonths() throws {
        let days = try #require(snapshot.lastDays(7, at: try date("2027-01-01T05:00:00Z"), calendar: try calendar()))
        #expect(days.map(\.minor) == [0, 0, 0, 0, 200, 3_000, 40_000])
    }

    @Test func lastDaysKeepOneEntryPerDayWhenClocksChange() throws {
        // New Zealand moved its clocks on 27 September 2026.
        let zone = try calendar("Pacific/Auckland")
        let days = try #require(snapshot.lastDays(7, at: try date("2026-09-29T00:00:00Z"), calendar: zone))
        #expect(days.map { SpendingSnapshot.dayKey($0.date, zone) } == Array(20_260_923...20_260_929))
    }

    @Test func hiddenAmountsAreNil() throws {
        let hidden = SpendingSnapshot(currency: .vnd, days: nil, categories: [])
        #expect(hidden.today(at: Date()) == nil)
        #expect(hidden.month(at: Date()) == nil)
        #expect(hidden.lastDays(7, at: Date()) == nil)
    }

    @Test func absurdAmountsDoNotCrash() throws {
        let huge = SpendingSnapshot(currency: .vnd, days: [20_261_201: .max, 20_261_202: .max], categories: [])
        #expect(huge.month(at: try date("2026-12-15T05:00:00Z"), calendar: try calendar())?.minor == .max)
    }
}

@Suite struct SnapshotStoreTests {
    private let shown = SpendingSnapshot(
        currency: .vnd, days: [20_261_225: 987_654], categories: [.init(id: UUID(), name: "Cà phê", icon: "cup.and.saucer")])
    private let hidden = SpendingSnapshot(currency: .vnd, days: nil, categories: [])

    @Test func theWidgetReadsWhatTheAppWrote() {
        let place = MemoryPlace()
        #expect(SnapshotStore(places: [place]).load() == nil)
        #expect(SnapshotStore(places: [place]).save(shown))
        #expect(SnapshotStore(places: [place]).load() == shown)
    }

    @Test func savingTheSameAgainIsNoChange() {
        let store = SnapshotStore(places: [MemoryPlace(), MemoryPlace()])
        #expect(store.save(shown))
        #expect(!store.save(shown))
    }

    @Test func onePlaceIsEnough() {
        let broken = MemoryPlace(), works = MemoryPlace()
        broken.refusesWrites = true
        let store = SnapshotStore(places: [broken, works])
        #expect(store.save(shown))
        #expect(store.load() == shown)
        #expect(!store.save(shown))
    }

    @Test func hidingRemovesTheAmountsFromEveryPlace() throws {
        let first = MemoryPlace(), second = MemoryPlace()
        let store = SnapshotStore(places: [first, second])
        store.save(shown)
        // Even where the new version can't be written.
        second.refusesWrites = true
        store.save(hidden)
        #expect(store.load() == hidden)
        #expect(second.data == nil)
        #expect(!String(decoding: try #require(first.data), as: UTF8.self).contains("987654"))
    }

    @Test func aRemovalRedrawsTheWidgetsOnce() {
        let place = MemoryPlace()
        let store = SnapshotStore(places: [place])
        store.save(shown)
        place.refusesWrites = true
        // The amounts are gone, so a widget still showing them has to be drawn again.
        #expect(store.save(hidden))
        #expect(place.data == nil)
        #expect(!store.save(hidden))
    }

    @Test func theGroupFileCanBeReplacedAndRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = GroupFile(directory: folder)
        #expect(try file.read() == nil)
        try file.write(Data("one".utf8))
        try file.write(Data("two".utf8))
        #expect(try file.read() == Data("two".utf8))
        try file.delete()
        #expect(try file.read() == nil)
    }
}

@Suite struct WidgetAmountsTests {
    @Test func turningTheAppLockOnHidesAmountsUntilTheUserSaysOtherwise() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let amounts = WidgetAmounts()
        #expect(amounts.areShown(lockIsOn: false, in: defaults))
        #expect(!amounts.areShown(lockIsOn: true, in: defaults))

        // Saying yes without a lock is no yes for the lock.
        amounts.setShown(true, lockIsOn: false, in: defaults)
        #expect(!amounts.areShown(lockIsOn: true, in: defaults))

        amounts.setShown(true, lockIsOn: true, in: defaults)
        #expect(amounts.areShown(lockIsOn: true, in: defaults))
    }
}

@Suite struct SigningProfileTests {
    private func profile(_ groups: [String]) -> Data {
        let list = groups.map { "<string>\($0)</string>" }.joined()
        let plist = """
            <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>\
            <key>com.apple.security.application-groups</key><array>\(list)</array></dict></dict></plist>
            """
        // The signature around it is not text.
        return Data([0x30, 0x82, 0xFF, 0x00]) + Data(plist.utf8) + Data([0x00, 0xFF, 0x3C])
    }

    @Test func findsARenamedGroup() {
        let data = profile(["group.com.other.app", "group.com.example.expenseapp.TEAM123456"])
        #expect(SigningProfile.appGroups(in: data, startingWith: "group.com.example.expenseapp")
            == ["group.com.example.expenseapp.TEAM123456"])
    }

    @Test func leavesOtherAppsGroupsAlone() {
        let similar = profile(["group.com.example.expenseapp2"])
        #expect(SigningProfile.appGroups(in: similar, startingWith: "group.com.example.expenseapp").isEmpty)
        #expect(SigningProfile.appGroups(in: profile(["group.a"]), startingWith: "").isEmpty)
    }

    @Test func aBrokenProfileHasNoGroups() {
        #expect(SigningProfile.appGroups(in: Data("<?xml nonsense".utf8), startingWith: "group.a").isEmpty)
        #expect(SigningProfile.appGroups(in: Data("</plist><?xml".utf8), startingWith: "group.a").isEmpty)
        #expect(SigningProfile.appGroups(in: Data(), startingWith: "group.a").isEmpty)
    }
}

@MainActor @Suite struct LogLinkTests {
    @Test func aLinkSurvivesTheTrip() throws {
        for link in [LogLink(), LogLink(categoryId: UUID())] {
            let url = try #require(link.url(scheme: "expenseapp"))
            #expect(LogLink(url) == link)
        }
    }

    @Test func otherAddressesAreNotForUs() throws {
        for text in ["expenseapp://shortcut", "expenseapp://", "expenseapp:log", "https://example.com/log"] {
            #expect(LogLink(try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    @Test func aBadCategoryStillOpensTheForm() throws {
        #expect(LogLink(try #require(URL(string: "expenseapp://log?category=1%27%20OR%201"))) == LogLink())
    }

    @Test func aLinkIsUsedOnce() {
        let inbox = LinkInbox()
        inbox.pending = LogLink()
        #expect(inbox.take() == LogLink())
        #expect(inbox.take() == nil)
        // Tapped, then left at the lock screen: hours later the form must not open by itself.
        inbox.pending = LogLink()
        #expect(inbox.hasFresh())
        #expect(!inbox.hasFresh(now: Date().addingTimeInterval(3_600)))
        #expect(inbox.pending == nil)
    }
}
