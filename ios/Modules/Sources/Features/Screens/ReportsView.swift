import SwiftUI

struct ReportsView: View {
    @Bindable var model: AppModel

    var body: some View {
        ContentUnavailableView {
            Label { Text(l: "reports.title") } icon: { Image(systemName: "chart.pie") }
        } description: {
            Text(l: "reports.comingSoon")
        }
        .navigationTitle(Text(l: "reports.title"))
        // TODO(week 6): Swift Charts by category and by month, converted with fx_rates.
    }
}
