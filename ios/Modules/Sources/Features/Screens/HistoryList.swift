import Foundation
import Persistence
import SwiftUI

/// The transactions that match a query, by month, newest first. Loads more while scrolling.
struct HistoryList: View {
    @Bindable var model: AppModel
    let query: HistoryQuery
    /// Shows how many match and their totals above the list.
    var showsTotals = true

    private static let pageSize = 100
    @State private var page: HistoryPage?
    @State private var limit = HistoryList.pageSize

    private struct Request: Equatable {
        let query: HistoryQuery
        let limit: Int
        /// Names are searched too, so the list runs again when the categories arrive.
        let categories: [CategoryRecord]
    }

    var body: some View {
        List {
            if let page, showsTotals, page.matchCount > 0 { totals(page) }
            ForEach(months, id: \.start) { month in
                Section {
                    ForEach(month.transactions, id: \.id) { row($0) }
                } header: {
                    Text(month.start, format: .dateTime.month(.wide).year())
                }
            }
            if let page, page.hasMore {
                // Both come from the loaded page: `onAppear` runs again for each new page, and
                // running twice for the same one changes nothing.
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .id(page.transactions.count)
                    .onAppear { limit = page.transactions.count + Self.pageSize }
            }
        }
        .overlay {
            if page?.matchCount == 0 {
                ContentUnavailableView { Text(l: query == HistoryQuery() ? "history.empty" : "history.noMatch") }
            }
        }
        .onChange(of: query) { limit = Self.pageSize }
        .task(id: Request(query: query, limit: limit, categories: model.categories)) {
            if !query.text.isEmpty {
                // Wait for a pause in typing.
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
            }
            await model.watchHistory(query, limit: limit) { page = $0 }
        }
    }

    private func totals(_ page: HistoryPage) -> some View {
        Section {
            LabeledContent { Text(page.matchCount, format: .number) } label: { Text(l: "history.count") }
            if !page.spent.isEmpty {
                LabeledContent { Text(model.amountsText(page.spent)) } label: { Text(l: "history.spent") }
            }
            if !page.received.isEmpty {
                LabeledContent { Text(model.amountsText(page.received)) } label: { Text(l: "history.received") }
            }
        }
        .monospacedDigit()
    }

    private func row(_ t: TransactionRecord) -> some View {
        TransactionLink(model: model, transaction: t)
            .swipeActions {
                Button(role: .destructive) {
                    Task { await model.delete(t) }
                } label: {
                    Label { Text(l: "common.delete") } icon: { Image(systemName: "trash") }
                }
            }
    }

    private var months: [(start: Date, transactions: [TransactionRecord])] {
        var months: [(start: Date, transactions: [TransactionRecord])] = []
        for t in page?.transactions ?? [] {
            let start = Calendar.current.dateInterval(of: .month, for: t.occurredAt)?.start ?? t.occurredAt
            if months.last?.start == start {
                months[months.count - 1].transactions.append(t)
            } else {
                months.append((start, [t]))
            }
        }
        return months
    }
}
