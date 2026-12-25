import Core
import Foundation
import GRDB

/// What a CSV import did, or would do.
public struct CSVImportReport: Equatable, Sendable {
    public struct BadRow: Equatable, Sendable {
        public let line: Int
        public let problem: EntryCSV.Problem
    }

    public var added = 0
    /// Deleted in the app, and brought back by the file.
    public var restored = 0
    /// In the app already. Left as they are, also when the file says something else.
    public var alreadyThere = 0
    public var newCategories: [String] = []
    public var newWallets: [String] = []
    public var badRows: [BadRow] = []
}

public enum CSVImportFailure: Error, Equatable {
    /// The file lacks these columns, so it isn't a list of entries.
    case missingColumns([String])
}

extension TransactionStore {
    /// Brings entries back from a file. Importing the same file again changes nothing.
    ///
    /// With `isPreview` the same work is done and then rolled back, so the preview can't differ from the import.
    public func importCSV(_ data: Data, isPreview: Bool, zone: TimeZone = .current, now: Date = Date(),
                          categoryName: @escaping @Sendable (CategoryRecord) -> String) async throws -> CSVImportReport {
        let rows = try CSVText.decode(CSVText.text(from: data))
        let file = try EntryFile(rows)
        return try await database.writer.writeWithoutTransaction { db in
            var report = CSVImportReport()
            try db.inTransaction {
                var importer = try EntryImporter(db, file: file, zone: zone, now: now, categoryName: categoryName)
                try importer.run()
                report = importer.report
                return isPreview ? .rollback : .commit
            }
            return report
        }
    }
}

/// A file with its columns found by name, in any order.
private struct EntryFile {
    let rows: [CSVText.Row]
    private let index: [EntryCSV.Column: Int]
    private let width: Int

    init(_ all: [CSVText.Row]) throws {
        let header = all.first?.cells.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? []
        var index: [EntryCSV.Column: Int] = [:]
        for column in EntryCSV.Column.allCases { index[column] = header.firstIndex(of: column.rawValue) }
        let needed: [EntryCSV.Column] = [.date, .type, .amount, .currency]
        let missing = needed.filter { index[$0] == nil }
        guard missing.isEmpty else { throw CSVImportFailure.missingColumns(missing.map(\.rawValue)) }
        self.index = index
        width = header.count
        rows = Array(all.dropFirst())
    }

    func raw(_ column: EntryCSV.Column, _ row: CSVText.Row) -> String {
        guard let i = index[column], i < row.cells.count else { return "" }
        return row.cells[i]
    }

    func cell(_ column: EntryCSV.Column, _ row: CSVText.Row) -> String {
        raw(column, row).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func zone(_ row: CSVText.Row) -> TimeZone? { TimeZone(identifier: cell(.timeZone, row)) }

    func hasExtraCells(_ row: CSVText.Row) -> Bool {
        row.cells.dropFirst(width).contains { !$0.allSatisfy(\.isWhitespace) }
    }

    /// 12,50 written without quotes: "50" landed in the next column.
    func hasSplitAmount(_ row: CSVText.Row) -> Bool {
        guard let next = index[.amount].map({ $0 + 1 }), next < row.cells.count else { return false }
        return (1...3).contains(row.cells[next].count) && row.cells[next].allSatisfy(\.isNumber)
    }

    /// Text the user or a shop wrote, exactly as it was. Nil when empty.
    func words(_ column: EntryCSV.Column, _ row: CSVText.Row) -> String? {
        let text = EntryCSV.unguarded(raw(column, row))
        return text.allSatisfy(\.isWhitespace) ? nil : text
    }
}

private struct EntryImporter {
    private(set) var report = CSVImportReport()
    private let db: Database
    private let file: EntryFile
    private let zone: TimeZone
    private let now: Date
    private let categoryName: (CategoryRecord) -> String
    private let order: EntryCSV.DayOrder?
    private var categories: [CategoryRecord]
    private var wallets: [PaymentMethodRecord]
    /// How often a row without an id came by, so two equal coffees stay two.
    private var seen: [[String]: Int] = [:]
    private var rowsByID: [UUID: [String]] = [:]

    init(_ db: Database, file: EntryFile, zone: TimeZone, now: Date, categoryName: @escaping (CategoryRecord) -> String) throws {
        self.db = db
        self.file = file
        self.zone = zone
        self.now = now
        self.categoryName = categoryName
        order = EntryCSV.dayOrder(of: file.rows.compactMap { row in
            EntryCSV.WrittenDate(file.cell(.date, row)).map {
                ($0, EntryCSV.exactMoment(file.cell(.occurredAt, row)), file.zone(row) ?? zone)
            }
        })
        categories = try CategoryRecord.filter(Column("deleted_at") == nil).order(Column("sort_order")).fetchAll(db)
        wallets = try PaymentMethodRecord.filter(Column("deleted_at") == nil).order(Column("created_at")).fetchAll(db)
    }

    mutating func run() throws {
        for row in file.rows {
            if let problem = try add(row) { report.badRows.append(.init(line: row.line, problem: problem)) }
        }
    }

    private mutating func add(_ row: CSVText.Row) throws -> EntryCSV.Problem? {
        if file.hasExtraCells(row) { return .cells }
        guard let kind = TransactionKind(rawValue: file.cell(.type, row).lowercased()) else { return .type }
        guard let currency = Currency(code: file.cell(.currency, row)) else { return .currency }
        guard !file.hasSplitAmount(row), let minor = EntryCSV.minorUnits(file.cell(.amount, row), currency) else { return .amount }
        let zone = file.zone(row) ?? zone
        let exact = EntryCSV.exactMoment(file.cell(.occurredAt, row))
        guard let moment = EntryCSV.moment(date: file.cell(.date, row), exact: exact, zone: zone, order: order) else { return .date }

        let writtenID = UUID(uuidString: file.cell(.id, row))
        if let writtenID, let other = rowsByID.updateValue(row.cells, forKey: writtenID), other != row.cells { return .repeatedID }
        let id = writtenID ?? stableID(row, kind, minor, currency, moment, zone)
        if var known = try TransactionRecord.filter(Column("id") == id.databaseText).fetchOne(db) {
            guard known.deletedAt != nil, known.mergedIntoId == nil else {
                report.alreadyThere += 1
                return nil
            }
            known.deletedAt = nil
            known.updatedAt = now
            known.version += 1
            try known.update(db)
            report.restored += 1
            return nil
        }

        try TransactionRecord(
            id: id, kind: kind, money: Money(minor: minor, currency: currency), occurredAt: moment, timeZone: zone,
            categoryId: category(row, kind), paymentMethodId: wallet(row, currency),
            merchant: file.words(.shop, row), note: file.words(.note, row),
            source: TransactionSource(rawValue: file.cell(.source, row).lowercased()) ?? .manual,
            needsReview: file.cell(.needsReview, row).lowercased() == "yes",
            sourceApp: file.words(.sourceApp, row), cardLast4: EntryCSV.last4(file.cell(.cardLast4, row)), now: now
        ).insert(db)
        report.added += 1
        return nil
    }

    private mutating func stableID(_ row: CSVText.Row, _ kind: TransactionKind, _ minor: Int64, _ currency: Currency,
                                   _ moment: Date, _ zone: TimeZone) -> UUID {
        // The clock on the wall, not the instant: the same file read in another country is still the same file.
        let wall = Int(moment.timeIntervalSince1970) + zone.secondsFromGMT(for: moment)
        let text = [EntryCSV.Column.category, .wallet, .shop, .note].map { file.cell($0, row) }
        let parts = [kind.rawValue, String(minor), currency.code, String(wall)] + text
        seen[parts, default: 0] += 1
        return EntryCSV.stableID(parts + [String(seen[parts, default: 1])])
    }

    /// By key, then by the name the app shows. A name it doesn't know becomes a new category.
    private mutating func category(_ row: CSVText.Row, _ kind: TransactionKind) throws -> UUID? {
        let key = file.cell(.categoryKey, row)
        if !key.isEmpty, let known = categories.first(where: { $0.systemKey == key && $0.kind == kind }) { return known.id }
        guard let name = file.words(.category, row) else { return nil }
        let sameKind = categories.filter { $0.kind == kind }
        if let known = match(name, in: sameKind, row, name: categoryName) { return known.id }
        let new = CategoryRecord(
            id: UUIDv7.make(now: now), systemKey: nil, kind: kind, name: name, icon: "tag", color: "#6B7280",
            sortOrder: (categories.map(\.sortOrder).max() ?? 0) + 1, isArchived: false,
            createdAt: now, updatedAt: now, deletedAt: nil, version: 1)
        try new.insert(db)
        categories.append(new)
        report.newCategories.append(name)
        return new.id
    }

    /// "Bạn" and "Bán" are two names. Only a list made by hand, without ids, may leave the marks out,
    /// and only when one name fits.
    private func match<T>(_ name: String, in all: [T], _ row: CSVText.Row, name nameOf: (T) -> String) -> T? {
        if let same = all.first(where: { nameOf($0).lowercased() == name.lowercased() }) { return same }
        guard file.cell(.id, row).isEmpty else { return nil }
        let folded = MerchantRules.fold(name)
        let close = all.filter { MerchantRules.fold(nameOf($0)) == folded }
        return close.count == 1 ? close.first : nil
    }

    /// By name and, where the file has them, kind, last digits and currency. Otherwise a new wallet.
    private mutating func wallet(_ row: CSVText.Row, _ currency: Currency) throws -> UUID? {
        guard let name = file.words(.wallet, row) else { return nil }
        let kind = PaymentMethodKind(rawValue: file.cell(.walletKind, row).lowercased())
        let last4 = EntryCSV.last4(file.cell(.walletLast4, row))
        let walletCurrency = Currency(code: file.cell(.walletCurrency, row))
        let fitting = wallets.filter {
            (kind == nil || $0.kind == kind) && (last4 == nil && kind == nil || $0.last4 == last4)
                && (walletCurrency == nil || $0.currency == walletCurrency?.code)
        }
        if let known = match(name, in: fitting, row, name: \.name) { return known.id }
        let new = PaymentMethodRecord(
            id: UUIDv7.make(now: now), name: name, kind: kind ?? (last4 == nil ? .cash : .card), last4: last4,
            currency: (walletCurrency ?? currency).code, now: now)
        try new.insert(db)
        wallets.append(new)
        report.newWallets.append(name)
        return new.id
    }
}
