import AutoLog
import BankNotifications
import Core
import Foundation
import Persistence

extension AppModel {
    private var recurringStore: RecurringStore { RecurringStore(database: store.database) }

    func observeRecurring() {
        recurringObservations.forEach { $0.cancel() }
        recurringObservations = [
            Task { [weak self, recurringStore] in
                do {
                    for try await statuses in recurringStore.observe() {
                        self?.recurring = statuses
                        // Also looks whether the new entry paid for something.
                        await self?.scheduleReminders()
                    }
                } catch { self?.lastError = error.localizedDescription }
            },
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in () }) {
                    await self?.refreshRecurring()
                }
            },
        ]
    }

    /// Also when the day may have changed with no new entry.
    func refreshRecurring() async {
        _ = await saved {
            recurring = try await recurringStore.statuses()
            return true
        }
    }

    func save(_ item: RecurringItemRecord) async -> Bool {
        await saved { try await recurringStore.save(item); return true }
    }

    func delete(_ item: RecurringItemRecord) async -> Bool {
        await saved { try await recurringStore.delete(item.id); return true }
    }

    func payments(of item: RecurringItemRecord) async -> [RecurringPayment] {
        (try? await recurringStore.payments(of: item.id)) ?? []
    }

    /// Entries the app already has that may be this payment.
    func candidates(for item: RecurringItemRecord, due: CalendarDay) async -> [RecurringCandidate] {
        (try? await recurringStore.candidates(for: item, due: due)) ?? []
    }

    func pay(_ item: RecurringItemRecord, due: CalendarDay, with entryId: UUID) async -> Bool {
        await saved { try await recurringStore.pay(item.id, due: due, with: entryId) }
    }

    func pay(_ item: RecurringItemRecord, due: CalendarDay, logging draft: TransactionDraft) async -> Bool {
        guard let entry = draft.newRecord() else { return false }
        return await saved { try await recurringStore.pay(item.id, due: due, logging: entry) }
    }

    /// Whether the day still waits to be paid.
    func isOpen(_ item: RecurringItemRecord, due: CalendarDay) -> Bool {
        recurring.contains { $0.id == item.id && ($0.next == due || $0.overdue.contains(due)) }
    }

    func skip(_ item: RecurringItemRecord, due: CalendarDay) async {
        _ = await saved { try await recurringStore.skip(item.id, due: due); return true }
    }

    func reopen(_ item: RecurringItemRecord, due: CalendarDay) async {
        _ = await saved { try await recurringStore.reopen(item.id, due: due); return true }
    }
}

extension CalendarDay {
    /// For display: noon, so no time zone moves it to another day.
    var displayDate: Date { date(hour: 12, in: .current) ?? Date() }
    var isPast: Bool { self < CalendarDay(Date(), in: .current) }
}

extension RecurringStatus {
    /// Late, or due within three days or the item's own reminder time.
    var isPressing: Bool {
        guard let due else { return false }
        return due.days(since: CalendarDay(Date(), in: .current)) <= max(3, item.remindDaysBefore ?? 0)
    }
}

extension RecurringItemRecord {
    /// "Every month", "Every 3 months".
    var repeatText: String { RecurringItemRecord.repeatText(unit, every: every) }

    static func repeatText(_ unit: RecurringUnit, every: Int) -> String {
        if every == 1 {
            return switch unit {
            case .week: L("recurring.every.week")
            case .month: L("recurring.every.month")
            case .year: L("recurring.every.year")
            }
        }
        return switch unit {
        case .week: String(format: L("recurring.every.weeks"), every)
        case .month: String(format: L("recurring.every.months"), every)
        case .year: String(format: L("recurring.every.years"), every)
        }
    }
}
