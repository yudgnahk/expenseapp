import Core
import Foundation
import GRDB

/// What the history list shows: words the user typed plus the filters they picked.
public struct HistoryQuery: Sendable, Hashable {
    public enum CategoryChoice: Sendable, Hashable {
        case any, uncategorized
        case only(UUID)
    }

    /// Every word must match. Accents are ignored, so "ca phe" finds "cà phê".
    public var text = ""
    /// Amounts read from `text` ("35k"). A word with a digit also matches a transaction of that amount.
    public var amounts: [Money] = []
    public var kind: TransactionKind?
    public var category: CategoryChoice = .any
    /// From `start` up to, but not including, `end`.
    public var interval: DateInterval?
    public var currency: String?
    public var needsReviewOnly = false

    public init() {}
}

/// The newest matches, and totals over every match, also those not loaded yet.
public struct HistoryPage: Sendable, Equatable {
    public var transactions: [TransactionRecord] = []
    public var matchCount = 0
    /// Per currency code. Currencies are never added together.
    public var spent: [String: Int64] = [:]
    public var received: [String: Int64] = [:]

    public init() {}

    public var hasMore: Bool { transactions.count < matchCount }
}

/// Quick choices for the period filter.
public enum HistoryPeriod: String, Sendable, CaseIterable, Identifiable {
    case all, thisMonth, lastMonth, last3Months, custom

    public var id: String { rawValue }

    /// `customDays` are the first and last day the user picked, in either order; both are included.
    public func interval(now: Date, customDays: (Date, Date), calendar: Calendar) -> DateInterval? {
        func months(from first: Int, to end: Int) -> DateInterval? {
            guard let this = calendar.dateInterval(of: .month, for: now)?.start,
                  let start = calendar.date(byAdding: .month, value: first, to: this),
                  let end = calendar.date(byAdding: .month, value: end, to: this) else { return nil }
            return DateInterval(start: start, end: end)
        }
        switch self {
        case .all: return nil
        case .thisMonth: return months(from: 0, to: 1)
        case .lastMonth: return months(from: -1, to: 0)
        case .last3Months: return months(from: -2, to: 1)
        case .custom:
            let first = calendar.startOfDay(for: min(customDays.0, customDays.1))
            let last = calendar.startOfDay(for: max(customDays.0, customDays.1))
            guard let end = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
            return DateInterval(start: first, end: end)
        }
    }
}

/// Lowercase, without accents, and with "đ" as "d": how searched words and stored text are compared.
public func searchFolded(_ text: String) -> String {
    // "đ" is a letter of its own, not a "d" with an accent, so folding leaves it alone.
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        .lowercased()
        .replacingOccurrences(of: "đ", with: "d")
}

extension TransactionStore {
    /// `categoryNames` holds the names as shown on screen, so a search finds them in the app's language.
    public func history(_ query: HistoryQuery, limit: Int, categoryNames: [UUID: String] = [:]) async throws -> HistoryPage {
        try await database.writer.read { db in
            try Self.fetchHistory(db, query, limit: limit, categoryNames: categoryNames)
        }
    }

    /// Live updates: a new page each time a transaction changes.
    public func observeHistory(
        _ query: HistoryQuery, limit: Int, categoryNames: [UUID: String] = [:]
    ) -> AsyncValueObservation<HistoryPage> {
        ValueObservation
            .tracking { db in try Self.fetchHistory(db, query, limit: limit, categoryNames: categoryNames) }
            .removeDuplicates()
            .values(in: database.writer)
    }

    /// The currencies the user has transactions in, for the currency filters.
    public func currencies() async throws -> [String] {
        try await database.writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT DISTINCT currency FROM transactions
                WHERE deleted_at IS NULL AND merged_into_id IS NULL ORDER BY currency
                """)
        }
    }

    static func fetchHistory(
        _ db: Database, _ query: HistoryQuery, limit: Int, categoryNames: [UUID: String]
    ) throws -> HistoryPage {
        var request = TransactionRecord.filter(Column("deleted_at") == nil && Column("merged_into_id") == nil)
        if let kind = query.kind { request = request.filter(Column("kind") == kind.rawValue) }
        switch query.category {
        case .any: break
        case .uncategorized: request = request.filter(Column("category_id") == nil)
        case .only(let id): request = request.filter(Column("category_id") == id.databaseText)
        }
        if let interval = query.interval {
            request = request.filter(Column("occurred_at") >= interval.start && Column("occurred_at") < interval.end)
        }
        if let currency = query.currency { request = request.filter(Column("currency") == currency) }
        if query.needsReviewOnly { request = request.filter(Column("needs_review") == true) }

        let newestFirst = request.order(Column("occurred_at").desc, Column("created_at").desc)

        var page = HistoryPage()
        let matcher = TextMatcher(query, categoryNames: categoryNames)
        if matcher.words.isEmpty {
            page.transactions = try newestFirst.limit(limit).fetchAll(db)
            let sums = request
                .select(Column("kind"), Column("currency"), count(Column("id")).forKey("n"), sum(Column("amount_minor")).forKey("total"))
                .group(Column("kind"), Column("currency"))
            for row in try Row.fetchAll(db, sums) {
                page.count(row["n"], kind: row["kind"], currency: row["currency"], minor: row["total"])
            }
        } else {
            // SQLite can't compare without accents, so every row in the filters is read. Only the
            // newest `limit` matches are decoded in full.
            let rows = try Row.fetchCursor(db, newestFirst)
            while let row = try rows.next() {
                guard matcher.matches(row) else { continue }
                if page.transactions.count < limit { page.transactions.append(try TransactionRecord(row: row)) }
                page.count(1, kind: row["kind"], currency: row["currency"], minor: row["amount_minor"])
            }
        }
        return page
    }
}

extension HistoryPage {
    fileprivate mutating func count(_ n: Int, kind: String, currency: String, minor: Int64) {
        matchCount += n
        switch TransactionKind(rawValue: kind) {
        case .expense: spent[currency, default: 0] += minor
        case .income: received[currency, default: 0] += minor
        case .transfer, nil: break
        }
    }
}

private struct TextMatcher {
    let words: [String]
    let amounts: [Money]
    /// By id as stored.
    let categoryNames: [String: String]

    init(_ query: HistoryQuery, categoryNames: [UUID: String]) {
        words = searchFolded(query.text).split(whereSeparator: \.isWhitespace).map(String.init)
        amounts = query.amounts
        self.categoryNames = Dictionary(uniqueKeysWithValues: categoryNames.map { ($0.key.databaseText, searchFolded($0.value)) })
    }

    func matches(_ row: Row) -> Bool {
        let texts: [String?] = [row["note"], row["merchant"], row["source_app"], row["card_last4"]]
        let own = searchFolded(texts.compactMap { $0 }.joined(separator: "\n"))
        let category = (row["category_id"] as String?).flatMap { categoryNames[$0] } ?? ""
        let minor: Int64 = row["amount_minor"]
        let currency: String = row["currency"]
        let hasAmount = amounts.contains { $0.minor == minor && $0.currency.code == currency }
        return words.allSatisfy { word in
            own.contains(word) || category.contains(word) || (hasAmount && word.contains(where: \.isNumber))
        }
    }
}
