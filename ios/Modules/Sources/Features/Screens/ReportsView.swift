import Combine
import Core
import Persistence
import SwiftUI

/// Spending of one month: charts by month and category, or a calendar by day.
/// One currency at a time: without exchange rates, amounts in different currencies can't be added.
struct ReportsView: View {
    private enum Mode: Hashable {
        case charts, calendar
    }

    /// A category or a day the user tapped, opened as a list.
    private struct Opened: Hashable {
        let title: String
        let query: HistoryQuery
    }

    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var mode = Mode.charts
    @State private var months = ReportMonths(now: Date(), calendar: .current)
    @State private var entries: [SpendingEntry] = []
    /// Nil until the user picks one: the main currency.
    @State private var pickedCurrency: Currency?
    @State private var opened: Opened?

    var body: some View {
        let currency = pickedCurrency ?? model.primaryCurrency
        let report = SpendingReport(entries: entries, months: months, currency: currency.code)
        List {
            Section { header(report, currency: currency) }
            switch mode {
            case .charts:
                Section {
                    MonthChart(report: report, currency: currency, selected: months.selected) { months.select($0) }
                } header: {
                    Text(l: "reports.byMonth")
                }
                Section { categoryRows(report, currency: currency) } header: { Text(l: "reports.byCategory") }
            case .calendar:
                Section {
                    SpendingCalendar(report: report, currency: currency, months: months) { day in
                        open(day: day, currency: currency)
                    }
                } footer: {
                    Text(l: "reports.calendarHint")
                }
            }
        }
        .navigationTitle(Text(l: "reports.title"))
        .navigationDestination(item: $opened) { opened in
            HistoryList(model: model, query: opened.query).navigationTitle(Text(verbatim: opened.title))
        }
        .task(id: months.interval) { await model.watchSpending(in: months.interval) { entries = $0 } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshMonths() }
        }
        .onAppear { refreshMonths() }
        // Posted on a background queue.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
            refreshMonths()
        }
    }

    private func refreshMonths() { months.refresh(now: Date(), calendar: .current) }

    // MARK: - Month, currency and total

    @ViewBuilder private func header(_ report: SpendingReport, currency: Currency) -> some View {
        Picker(selection: $mode) {
            Text(l: "reports.charts").tag(Mode.charts)
            Text(l: "reports.calendar").tag(Mode.calendar)
        } label: {
            Text(l: "reports.title")
        }
        .pickerStyle(.segmented)

        HStack {
            Button { months.move(by: -1) } label: {
                Label { Text(l: "reports.previousMonth") } icon: { Image(systemName: "chevron.left") }
            }
            Spacer()
            Text(months.selected, format: .dateTime.month(.wide).year()).font(.headline)
            Spacer()
            Button { months.move(by: 1) } label: {
                Label { Text(l: "reports.nextMonth") } icon: { Image(systemName: "chevron.right") }
            }
            .disabled(!months.canGoForward)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)

        VStack(alignment: .leading, spacing: 4) {
            Text(l: "history.spent").font(.subheadline).foregroundStyle(.secondary)
            Text(Money(minor: report.total, currency: currency).formatted())
                .font(.title.weight(.semibold))
                .monospacedDigit()
            if !report.otherCurrencies.isEmpty {
                Text(String(format: L("reports.notIncluded"), model.amountsText(report.otherCurrencies)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        let currencies = currencyChoices(shown: currency)
        if currencies.count > 1 {
            Picker(selection: Binding(get: { currency }, set: { pickedCurrency = $0 })) {
                ForEach(currencies, id: \.self) { Text(verbatim: $0.code).tag($0) }
            } label: {
                Text(l: "history.currency")
            }
        }
    }

    private func currencyChoices(shown: Currency) -> [Currency] {
        let codes = Set(entries.map(\.currency)).union([shown.code, model.primaryCurrency.code])
        return model.mainFirst(codes.sorted()).compactMap { Currency(code: $0) }
    }

    // MARK: - Categories

    @ViewBuilder private func categoryRows(_ report: SpendingReport, currency: Currency) -> some View {
        if report.categories.isEmpty {
            Text(l: "reports.empty").foregroundStyle(.secondary)
        }
        ForEach(report.categories) { item in
            let category = model.category(for: item.id)
            let name = item.id == nil ? L("history.uncategorized") : categoryName(key: category?.systemKey, custom: category?.name)
            Button { open(category: item.id, name: name, currency: currency) } label: {
                CategoryBar(
                    name: name, icon: category?.icon ?? "questionmark.circle", color: Color(hex: category?.color) ?? .secondary,
                    amount: Money(minor: item.minor, currency: currency).formatted(), share: item.share
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Opening a list

    private func open(category id: UUID?, name: String, currency: Currency) {
        var query = spendingQuery(in: months.selectedInterval, currency: currency)
        query.category = id.map { .only($0) } ?? .uncategorized
        opened = Opened(title: name, query: query)
    }

    private func open(day: Date, currency: Currency) {
        guard let interval = months.calendar.dateInterval(of: .day, for: day) else { return }
        opened = Opened(
            title: day.formatted(date: .abbreviated, time: .omitted), query: spendingQuery(in: interval, currency: currency)
        )
    }

    /// The rows behind a number on this screen, so the list adds up to it.
    private func spendingQuery(in interval: DateInterval, currency: Currency) -> HistoryQuery {
        var query = HistoryQuery()
        query.kind = .expense
        query.interval = interval
        query.currency = currency.code
        return query
    }
}

/// One category: its name and amount, and a bar for its part of the month.
private struct CategoryBar: View {
    let name: String
    let icon: String
    let color: Color
    let amount: String
    let share: Double

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 28)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(name)
                    Spacer()
                    Text(amount).monospacedDigit()
                }
                HStack {
                    ProgressView(value: share).tint(color)
                    Text(share, format: .percent.precision(.fractionLength(0)))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: "\(amount), \(share.formatted(.percent.precision(.fractionLength(0))))"))
    }
}
