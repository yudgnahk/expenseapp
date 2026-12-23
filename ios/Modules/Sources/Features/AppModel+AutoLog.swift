import AutoLog
import BankNotifications
import Core
import Foundation
import Persistence

/// iCloud links that add the ready-made shortcuts. Nil until the owner has made them on an iPhone.
public struct ShortcutLinks: Sendable {
    public var notifications: URL?
    public var applePay: URL?

    public init(notifications: URL? = nil, applePay: URL? = nil) {
        self.notifications = notifications
        self.applePay = applePay
    }
}

extension AppModel {
    private var cards: CardStore? { autoLogger.map { CardStore(database: $0.database) } }
    private var review: ReviewStore? { autoLogger.map { ReviewStore(database: $0.database) } }

    func observeAutoLog() {
        autoLogObservations.forEach { $0.cancel() }
        guard let cards, let review else { return }
        autoLogObservations = [
            Task { [weak self] in
                do {
                    for try await open in cards.observeOpen() {
                        self?.openStatements = open
                        await self?.scheduleReminders()
                    }
                } catch { self?.lastError = error.localizedDescription }
            },
            Task { [weak self] in
                do {
                    for try await rows in review.observeUnclear() { self?.unclearNotifications = rows }
                } catch { self?.lastError = error.localizedDescription }
            },
        ]
    }

    /// When the app comes to the front: finish reading what arrived in the background, and set the reminders again.
    func refreshAutoLog() async {
        guard let autoLogger else { return }
        await attempt { try await autoLogger.processPending() }
        await scheduleReminders()
    }

    func scheduleReminders() async {
        guard let autoLogger else { return }
        await attempt { try await CardReminderScheduler.refresh(database: autoLogger.database) }
    }

    // MARK: - Cards

    func setPaid(_ isPaid: Bool, _ item: OpenStatement) async { await attempt { try await cards?.setPaid(isPaid, id: item.id) } }
    func confirm(_ item: OpenStatement) async { await attempt { try await cards?.confirm(id: item.id) } }
    func delete(_ item: OpenStatement) async { await attempt { try await cards?.delete(id: item.id) } }

    // MARK: - Inbox

    func ignoredNotifications() async -> [InboxRecord] { (try? await review?.ignored()) ?? [] }
    func lastNotificationDate() async -> Date? { try? await review?.lastReceived() }
    func resolve(_ row: InboxRecord, as reading: NotificationReading) async {
        await attempt { try await review?.resolve(row.id, as: reading) }
    }

    // MARK: - Auto-logged transactions

    func mergedReports(of t: TransactionRecord) async -> [TransactionRecord] { (try? await review?.merged(into: t.id)) ?? [] }
    func possibleDuplicate(of t: TransactionRecord) async -> TransactionRecord? {
        guard let id = t.possibleDuplicateOfId else { return nil }
        return try? await review?.transaction(id)
    }
    func split(_ t: TransactionRecord) async { await attempt { try await review?.split(t.id) } }
    func confirm(_ t: TransactionRecord) async { await attempt { try await review?.confirm(t.id) } }
    func settleDuplicate(_ t: TransactionRecord, isSame: Bool) async {
        await attempt { try await review?.settleDuplicate(t.id, isSame: isSame) }
    }

    private func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch { lastError = error.localizedDescription }
    }
}
