import Core
import Foundation
import GRDB
import WidgetData

/// What the widgets show. Only reads the database.
extension TransactionStore {
    static let quickCategoryCount = 4

    /// `showsAmounts` false leaves out the amounts and which categories are used most.
    public func spendingSnapshot(currency: Currency, showsAmounts: Bool, now: Date = Date(), calendar: Calendar = .local,
                                 categoryName: (CategoryRecord) -> String) throws -> SpendingSnapshot {
        try database.writer.read { db in
            SpendingSnapshot(
                currency: currency,
                days: showsAmounts ? try Self.spentByDay(currency, now: now, calendar: calendar, db) : nil,
                categories: try Self.quickCategories(byUse: showsAmounts, now: now, db).map {
                    SpendingSnapshot.QuickCategory(id: $0.id, name: categoryName($0), icon: $0.icon)
                })
        }
    }

    /// One value now, then one after each change to entries or categories.
    public func observeSnapshotChanges() -> AsyncValueObservation<Int> {
        ValueObservation
            .tracking(region: Table("transactions"), Table("categories")) { _ in 0 }
            .values(in: database.writer)
    }

    /// From the start of the month, or six days ago if that is earlier. No end: entries dated later count when their day comes.
    private static func spentByDay(_ currency: Currency, now: Date, calendar: Calendar, _ db: Database) throws -> [Int: Int64] {
        let today = calendar.startOfDay(for: now)
        let start = min(calendar.dateInterval(of: .month, for: now)?.start ?? today,
                        calendar.date(byAdding: .day, value: -6, to: today) ?? today)
        // The same rows as `expenseTotals`. Days are cut here and not in SQL, which does not know the phone's time zone.
        let rows = try Row.fetchCursor(db, sql: """
            SELECT occurred_at, amount_minor FROM transactions
            WHERE kind = 'expense' AND deleted_at IS NULL AND merged_into_id IS NULL AND currency = ? AND occurred_at >= ?
            """, arguments: [currency.code, start])
        var days: [Int: Int64] = [:]
        while let row = try rows.next() {
            let day = SpendingSnapshot.dayKey(row["occurred_at"], calendar)
            days[day] = SpendingSnapshot.sum(days[day] ?? 0, row["amount_minor"])
        }
        return days
    }

    /// The categories used most in the last 60 days, then the first ones in the user's order.
    private static func quickCategories(byUse: Bool, now: Date, _ db: Database) throws -> [CategoryRecord] {
        try CategoryRecord.fetchAll(db, sql: """
            SELECT c.* FROM categories c
            LEFT JOIN (
                SELECT category_id, COUNT(*) AS uses FROM transactions
                WHERE ? AND kind = 'expense' AND deleted_at IS NULL AND merged_into_id IS NULL AND occurred_at >= ?
                GROUP BY category_id
            ) t ON t.category_id = c.id
            WHERE c.kind = 'expense' AND c.deleted_at IS NULL AND c.is_archived = 0
            ORDER BY COALESCE(t.uses, 0) DESC, c.sort_order
            LIMIT ?
            """, arguments: [byUse, now.addingTimeInterval(-60 * 86_400), quickCategoryCount])
    }
}
