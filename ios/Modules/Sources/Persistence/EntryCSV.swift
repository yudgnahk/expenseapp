import Core
import Foundation
import GRDB

/// The entries as a CSV file the user can open in Excel, and bring back into the app.
public enum EntryCSV {
    /// The file's header. English and fixed, so a file from a Vietnamese phone opens on an English one.
    enum Column: String, CaseIterable {
        case id, date, type, amount, currency, category
        case categoryKey = "category_key"
        case wallet
        case walletKind = "wallet_kind"
        case walletLast4 = "wallet_last4"
        case walletCurrency = "wallet_currency"
        case shop, note, source
        case sourceApp = "source_app"
        case cardLast4 = "card_last4"
        case needsReview = "needs_review"
        /// The exact moment. `date` is the same one for people, to the minute.
        case occurredAt = "occurred_at"
        case timeZone = "time_zone"
    }

    /// Spreadsheets run a cell that starts like this as a formula, and shop names come from other people's messages.
    /// Such text gets a ' in front, which the import takes away again.
    private static let risky: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r", "\n", "'"]

    static func guarded(_ text: String) -> String {
        text.unicodeScalars.first.map(risky.contains) == true ? "'" + text : text
    }

    static func unguarded(_ text: String) -> String {
        let scalars = text.unicodeScalars
        guard scalars.first == "'", let second = scalars.dropFirst().first, risky.contains(second) else { return text }
        return String(scalars.dropFirst())
    }

    static func exactTime(_ zone: TimeZone = .gmt, fraction: Bool = true) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZoneSeparator: .colon, includingFractionalSeconds: fraction, timeZone: zone)
    }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// 1250 US cents are "12.50", or "12,50" for a spreadsheet that reads it that way.
    static func amount(_ money: Money, decimalMark: String) -> String {
        let exponent = money.currency.exponent
        guard exponent > 0 else { return String(money.minor) }
        let digits = String(repeating: "0", count: max(0, exponent + 1 - String(money.minor).count)) + String(money.minor)
        return String(digits.dropLast(exponent)) + decimalMark + String(digits.suffix(exponent))
    }

    /// What one exported row is made from.
    struct Row {
        let entry: TransactionRecord
        let money: Money
        let category: CategoryRecord?
        /// What the app calls the category, in the user's language.
        let categoryName: String?
        let wallet: PaymentMethodRecord?
        let decimalMark: String
        private var zone: TimeZone { TimeZone(identifier: entry.timeZone) ?? .gmt }

        func value(of column: Column) -> String {
            switch column {
            case .id: entry.id.databaseText
            case .date: localTime
            case .type: entry.kind.rawValue
            case .amount: amount(money, decimalMark: decimalMark)
            case .currency: entry.currency
            case .category: guarded(categoryName ?? "")
            case .categoryKey: category?.systemKey ?? ""
            case .wallet: guarded(wallet?.name ?? "")
            case .walletKind: wallet?.kind.rawValue ?? ""
            case .walletLast4: wallet?.last4 ?? ""
            case .walletCurrency: wallet?.currency ?? ""
            case .shop: guarded(entry.merchant ?? "")
            case .note: guarded(entry.note ?? "")
            case .source: entry.source.rawValue
            case .sourceApp: guarded(entry.sourceApp ?? "")
            case .cardLast4: entry.cardLast4 ?? ""
            case .needsReview: entry.needsReview ? "yes" : ""
            // Stored to the millisecond, but the formatter cuts .999 down to .998 without this nudge.
            case .occurredAt: entry.occurredAt.addingTimeInterval(0.0002).formatted(exactTime(zone))
            case .timeZone: entry.timeZone
            }
        }

        private var localTime: String {
            let day = calendar(zone).dateComponents([.year, .month, .day, .hour, .minute], from: entry.occurredAt)
            return String(format: "%04d-%02d-%02d %02d:%02d",
                          day.year ?? 0, day.month ?? 0, day.day ?? 0, day.hour ?? 0, day.minute ?? 0)
        }
    }
}

extension TransactionStore {
    /// Every entry in the lists, oldest first. Deleted entries and second reports of one purchase are left out.
    /// - Parameter categoryName: what the app calls a category, in the user's language.
    public func exportCSV(separator: CSVText.Separator,
                          categoryName: @escaping @Sendable (CategoryRecord) -> String) async throws -> (data: Data, count: Int) {
        try await database.writer.read { db in
            let categories = try Dictionary(uniqueKeysWithValues: CategoryRecord.fetchAll(db).map { ($0.id, $0) })
            let wallets = try Dictionary(uniqueKeysWithValues:
                PaymentMethodRecord.filter(Column("deleted_at") == nil).fetchAll(db).map { ($0.id, $0) })
            var rows = [EntryCSV.Column.allCases.map(\.rawValue)]
            let entries = try TransactionRecord
                .filter(Column("deleted_at") == nil && Column("merged_into_id") == nil)
                .order(Column("occurred_at"), Column("id"))
                .fetchCursor(db)
            while let t = try entries.next() {
                // Every row was made from a `Money`, so this never skips one.
                guard let money = t.money else { continue }
                let category = t.categoryId.flatMap { categories[$0] }
                let row = EntryCSV.Row(entry: t, money: money, category: category, categoryName: category.map(categoryName),
                                       wallet: t.paymentMethodId.flatMap { wallets[$0] }, decimalMark: separator == .semicolon ? "," : ".")
                rows.append(EntryCSV.Column.allCases.map(row.value))
            }
            return (CSVText.encode(rows, separator: separator), rows.count - 1)
        }
    }
}
