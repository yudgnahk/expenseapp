import Charts
import Core
import Persistence
import SwiftUI

/// Spending per month as columns. Tapping a column picks that month.
struct MonthChart: View {
    let report: SpendingReport
    let currency: Currency
    let selected: Date
    let onSelect: (Date) -> Void

    var body: some View {
        Chart(report.months) { month in
            BarMark(
                x: .value(L("reports.month"), label(month.start)),
                y: .value(L("history.spent"), height(month.minor)),
                width: .fixed(24)
            )
            .cornerRadius(4)
            .foregroundStyle(month.start == selected ? Color.accentColor : Color.accentColor.opacity(0.35))
            .annotation(position: .top) {
                if month.start == selected, month.minor > 0 {
                    Text(verbatim: Money(minor: month.minor, currency: currency).compactText).font(.caption).monospacedDigit()
                }
            }
            .accessibilityLabel(Text(month.start, format: .dateTime.month(.wide).year()))
            .accessibilityValue(Text(verbatim: Money(minor: month.minor, currency: currency).formatted()))
        }
        // All six months in order, also the ones without spending.
        .chartXScale(domain: report.months.map { label($0.start) })
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(amount, format: .number.notation(.compactName))
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame,
                              let tapped = proxy.value(atX: location.x - geometry[frame].origin.x, as: String.self),
                              let month = report.months.first(where: { label($0.start) == tapped }) else { return }
                        onSelect(month.start)
                    }
            }
        }
        .frame(height: 200)
        .padding(.vertical, 8)
    }

    /// Unique within six months.
    private func label(_ month: Date) -> String { month.formatted(.dateTime.month(.abbreviated)) }

    /// Only for the height of a column. Sums stay in whole minor units.
    private func height(_ minor: Int64) -> Double {
        NSDecimalNumber(decimal: Money(minor: minor, currency: currency).decimal).doubleValue
    }
}
