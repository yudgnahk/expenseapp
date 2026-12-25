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
                let wallet = t.paymentMethodId.flatMap { wallets[$0] }
                let zone = TimeZone(identifier: t.timeZone) ?? .gmt
                let day = EntryCSV.calendar(zone).dateComponents([.year, .month, .day, .hour, .minute], from: t.occurredAt)
                rows.append(EntryCSV.Column.allCases.map { column in
                    switch column {
                    case .id: t.id.databaseText
                    case .date: String(format: "%04d-%02d-%02d %02d:%02d",
                                       day.year ?? 0, day.month ?? 0, day.day ?? 0, day.hour ?? 0, day.minute ?? 0)
                    case .type: t.kind.rawValue
                    case .amount: EntryCSV.amount(money, decimalMark: separator == .semicolon ? "," : ".")
                    case .currency: t.currency
                    case .category: EntryCSV.guarded(category.map(categoryName) ?? "")
                    case .categoryKey: category?.systemKey ?? ""
                    case .wallet: EntryCSV.guarded(wallet?.name ?? "")
                    case .walletKind: wallet?.kind.rawValue ?? ""
                    case .walletLast4: wallet?.last4 ?? ""
                    case .walletCurrency: wallet?.currency ?? ""
                    case .shop: EntryCSV.guarded(t.merchant ?? "")
                    case .note: EntryCSV.guarded(t.note ?? "")
                    case .source: t.source.rawValue
                    case .sourceApp: EntryCSV.guarded(t.sourceApp ?? "")
                    case .cardLast4: t.cardLast4 ?? ""
                    case .needsReview: t.needsReview ? "yes" : ""
                    // Stored to the millisecond, but the formatter cuts .999 down to .998 without this nudge.
                    case .occurredAt: t.occurredAt.addingTimeInterval(0.0002).formatted(EntryCSV.exactTime(zone))
                    case .timeZone: t.timeZone
                    }
                })
            }
            return (CSVText.encode(rows, separator: separator), rows.count - 1)
        }
    }
}
