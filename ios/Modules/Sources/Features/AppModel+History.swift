import Core
import Foundation
import OnDeviceParser
import Persistence

/// What the user typed and picked on the History screen.
struct HistoryFilter: Equatable {
    var text = ""
    var kind: TransactionKind?
    var category: HistoryQuery.CategoryChoice = .any
    var period: HistoryPeriod = .all
    var firstDay = Date()
    var lastDay = Date()
    var currency: String?
    var needsReviewOnly = false

    /// Something was picked in the filter sheet.
    var hasChoices: Bool {
        kind != nil || category != .any || period != .all || currency != nil || needsReviewOnly
    }

    mutating func clearChoices() {
        let text = text
        self = HistoryFilter()
        self.text = text
    }
}

extension AppModel {
    func query(for filter: HistoryFilter) -> HistoryQuery {
        var query = HistoryQuery()
        let text = filter.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // An amount without a currency may be in any of them.
        query.search(for: text, amounts: Currency.supported.flatMap { currency in
            AmountParser.findAll(in: text, defaultCurrency: currency).map { ($0.range, $0.money) }
        })
        query.kind = filter.kind
        query.category = filter.category
        query.interval = filter.period.interval(now: Date(), customDays: (filter.firstDay, filter.lastDay), calendar: .current)
        query.currency = filter.currency
        query.needsReviewOnly = filter.needsReviewOnly
        return query
    }

    /// Calls `onChange` with the matches now and after every change, until the calling task is cancelled.
    func watchHistory(_ query: HistoryQuery, limit: Int, onChange: (HistoryPage) -> Void) async {
        let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, categoryName(key: $0.systemKey, custom: $0.name)) })
        do {
            for try await page in store.observeHistory(query, limit: limit, categoryNames: names) { onChange(page) }
        } catch is CancellationError {
            // The view went away or the query changed.
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Calls `onChange` with every expense in the interval now and after every change, until the calling task is cancelled.
    func watchSpending(in interval: DateInterval, onChange: ([SpendingEntry]) -> Void) async {
        do {
            for try await entries in store.observeSpending(in: interval) { onChange(entries) }
        } catch is CancellationError {
            // The view went away or the months changed.
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Currencies the user has transactions in, the main one first.
    func usedCurrencies() async -> [String] {
        mainFirst((try? await store.currencies()) ?? [])
    }

    /// "35.000 ₫ · 4,50 $": one amount per currency, never added together.
    func amountsText(_ totals: [String: Int64]) -> String {
        mainFirst(totals.keys.sorted())
            .compactMap { code in Currency(code: code).map { Money(minor: totals[code] ?? 0, currency: $0).formatted() } }
            .joined(separator: " · ")
    }

    func mainFirst(_ codes: [String]) -> [String] {
        codes.filter { $0 == primaryCurrency.code } + codes.filter { $0 != primaryCurrency.code }
    }
}

extension Money {
    /// "135K" or "135 N": for places too small for the full amount.
    var compactText: String {
        decimal.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }
}
