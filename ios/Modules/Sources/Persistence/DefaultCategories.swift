import Core
import Foundation
import GRDB

/// The built-in categories, inserted on first run so the app works offline.
/// Keys, icons and colors match backend/internal/categories/defaults.go.
/// Names are shown from the String Catalog by key (category.<key>) until the user renames one.
public enum DefaultCategories {
    public struct Entry: Sendable {
        public let key: String
        public let kind: TransactionKind
        public let icon: String
        public let color: String
    }

    public static let all: [Entry] = [
        Entry(key: "food", kind: .expense, icon: "fork.knife", color: "#F97316"),
        Entry(key: "coffee", kind: .expense, icon: "cup.and.saucer", color: "#A16207"),
        Entry(key: "groceries", kind: .expense, icon: "cart", color: "#16A34A"),
        Entry(key: "transport", kind: .expense, icon: "car", color: "#2563EB"),
        Entry(key: "shopping", kind: .expense, icon: "bag", color: "#DB2777"),
        Entry(key: "bills", kind: .expense, icon: "doc.text", color: "#7C3AED"),
        Entry(key: "housing", kind: .expense, icon: "house", color: "#0F766E"),
        Entry(key: "health", kind: .expense, icon: "cross.case", color: "#DC2626"),
        Entry(key: "entertainment", kind: .expense, icon: "film", color: "#9333EA"),
        Entry(key: "education", kind: .expense, icon: "book", color: "#0284C7"),
        Entry(key: "travel", kind: .expense, icon: "airplane", color: "#0891B2"),
        Entry(key: "gifts", kind: .expense, icon: "gift", color: "#E11D48"),
        Entry(key: "family", kind: .expense, icon: "figure.2.and.child.holdinghands", color: "#CA8A04"),
        Entry(key: "other", kind: .expense, icon: "ellipsis.circle", color: "#6B7280"),
        Entry(key: "salary", kind: .income, icon: "banknote", color: "#15803D"),
        Entry(key: "other_income", kind: .income, icon: "plus.circle", color: "#4D7C0F"),
    ]

    static func seed(_ db: Database, now: Date = Date()) throws {
        for (i, e) in all.enumerated() {
            try CategoryRecord(
                id: UUIDv7.make(now: now), systemKey: e.key, kind: e.kind, name: nil,
                icon: e.icon, color: e.color, sortOrder: i, isArchived: false,
                createdAt: now, updatedAt: now, deletedAt: nil, version: 1
            ).insert(db)
        }
    }
}
