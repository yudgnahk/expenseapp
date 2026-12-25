import Core
import Foundation
import GRDB

/// Remembers which category the user gave a shop, and gives it to later entries from the same shop.
public enum MerchantRules {
    /// What makes two spellings the same shop: "HIGHLANDS COFFEE 123 HCM VNM" and "Highlands Coffee" are both
    /// "highlands coffee". Nil when there is no name in the text.
    public static func pattern(for merchant: String) -> String? {
        let all = fold(merchant).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // Branch numbers and order codes change from one purchase to the next. A first word like "gs25" is the name.
        var words = all.enumerated().filter { i, word in
            !word.contains(where: \.isNumber) || (i == 0 && word.contains(where: \.isLetter))
        }.map(\.element)
        while let place = places.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) {
            words.removeLast(place.count)
        }
        if words.isEmpty { words = all }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Banks add the city and country after the name.
    private static let places: [[String]] = [
        ["vn"], ["vnm"], ["vietnam"], ["viet", "nam"], ["hcm"], ["hcmc"], ["tphcm"], ["tp"], ["ho", "chi", "minh"],
        ["hn"], ["hanoi"], ["ha", "noi"],
    ]

    /// The remembered category, when it still exists and fits the kind of entry.
    public static func category(for merchant: String?, kind: TransactionKind, _ db: Database) throws -> UUID? {
        guard let pattern = merchant.flatMap(pattern(for:)),
              var rule = try MerchantRuleRecord.filter(Column("pattern") == pattern && Column("deleted_at") == nil).fetchOne(db),
              let id = rule.categoryId,
              try isUsable(category: id, kind: kind, db)
        else { return nil }
        rule.hitCount += 1
        try rule.update(db)
        return id
    }

    /// Saves the choice, and uses it for this shop's entries that have no category yet.
    static func remember(category id: UUID, for merchant: String, kind: TransactionKind, now: Date, _ db: Database) throws {
        guard let pattern = pattern(for: merchant), try isUsable(category: id, kind: kind, db) else { return }
        if var rule = try MerchantRuleRecord.filter(Column("pattern") == pattern).fetchOne(db) {
            // A shop has one rule. A refund filed as income must not replace the category of its purchases.
            let holdsExpense = try rule.deletedAt == nil && rule.categoryId.map { try isUsable(category: $0, kind: .expense, db) } ?? false
            if kind == .expense || !holdsExpense { rule.categoryId = id }
            rule.deletedAt = nil
            rule.updatedAt = now
            rule.version += 1
            try rule.update(db)
        } else {
            try MerchantRuleRecord(id: UUIDv7.make(now: now), pattern: pattern, categoryId: id, paymentMethodId: nil, hitCount: 0,
                                   createdAt: now, updatedAt: now, deletedAt: nil, version: 1).insert(db)
        }
        let open = try TransactionRecord
            .filter(Column("deleted_at") == nil && Column("merged_into_id") == nil && Column("category_id") == nil
                && Column("merchant") != nil && Column("kind") == kind.rawValue)
            .fetchAll(db)
        for var t in open where t.merchant.flatMap(Self.pattern(for:)) == pattern {
            t.categoryId = id
            t.updatedAt = now
            t.version += 1
            try t.update(db)
        }
    }

    private static func isUsable(category id: UUID, kind: TransactionKind, _ db: Database) throws -> Bool {
        try CategoryRecord
            .filter(Column("id") == id.databaseText && Column("kind") == kind.rawValue
                && Column("deleted_at") == nil && Column("is_archived") == false)
            .fetchCount(db) > 0
    }

    private static func fold(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "đ", with: "d")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }
}
