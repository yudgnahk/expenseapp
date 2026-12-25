import Core
import Persistence
import SwiftUI

/// A month as a grid of days with what was spent on each. Darker days are the more expensive ones.
struct SpendingCalendar: View {
    let report: SpendingReport
    let currency: Currency
    let month: DateInterval
    let onOpen: (Date) -> Void

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, name in
                Text(verbatim: name).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            ForEach(Array(SpendingReport.calendarCells(for: month, calendar: calendar).enumerated()), id: \.offset) { _, date in
                if let date { cell(date) } else { Color.clear }
            }
        }
        .padding(.vertical, 8)
        // Seven columns leave no room for the largest text sizes; VoiceOver reads the full amounts.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    @ViewBuilder private func cell(_ date: Date) -> some View {
        if let day = report.days[date] {
            let amount = Money(minor: day.minor, currency: currency)
            Button { onOpen(date) } label: {
                cellBody(date, amount: amount.compactText)
                    .background(Color.accentColor.opacity(0.1 * Double(day.level)), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(date, format: .dateTime.day().month(.wide).weekday(.wide)))
            .accessibilityValue(Text(verbatim: amount.formatted()))
        } else {
            cellBody(date, amount: " ").foregroundStyle(.secondary)
        }
    }

    private func cellBody(_ date: Date, amount: String) -> some View {
        VStack(spacing: 2) {
            Text(calendar.component(.day, from: date), format: .number).font(.subheadline)
            Text(verbatim: amount).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .overlay {
            if calendar.isDateInToday(date) {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 1.5)
            }
        }
    }

    /// Short names, starting on the user's first day of the week.
    private var weekdays: [String] {
        let names = calendar.shortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }
}
