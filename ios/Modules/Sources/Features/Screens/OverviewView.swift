import Core
import Persistence
import SwiftUI

struct OverviewView: View {
    @Bindable var model: AppModel
    @Binding var showingLog: Bool
    @State private var quickText = ""
    @State private var feedback: LocalizedStringKey?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(l: "overview.spentThisMonth")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(monthTotalText)
                        .font(.largeTitle.weight(.semibold))
                        .monospacedDigit()
                }
                .padding(.vertical, 8)
            }

            AttentionSection(model: model)
            BudgetSection(model: model)
            RecurringSection(model: model)

            Section {
                TextField(text: $quickText) { Text(l: "overview.quickPlaceholder") }
                    .submitLabel(.done)
                    .onSubmit(submitQuick)
                if let feedback {
                    Text(feedback, bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(l: "overview.quickHeader")
            }

            Section {
                if model.recent.isEmpty {
                    Text(l: "overview.empty").foregroundStyle(.secondary)
                }
                ForEach(model.recent.prefix(10), id: \.id) { t in
                    TransactionLink(model: model, transaction: t)
                }
            } header: {
                Text(l: "overview.recent")
            }
        }
        .navigationTitle(Text(l: "overview.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingLog = true } label: {
                    Label { Text(l: "log.open") } icon: { Image(systemName: "plus.circle.fill") }
                }
            }
        }
    }

    private var monthTotalText: String {
        let minor = model.monthTotals[model.primaryCurrency.code] ?? 0
        return Money(minor: minor, currency: model.primaryCurrency).formatted()
    }

    private func submitQuick() {
        let text = quickText
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task {
            switch await model.quickAdd(text) {
            case .saved:
                quickText = ""
                feedback = "overview.saved"
            case .needsReview:
                feedback = "overview.needsReview"
            }
        }
    }
}

struct TransactionRow: View {
    let transaction: TransactionRecord
    let category: CategoryRecord?

    var body: some View {
        HStack {
            Image(systemName: category?.icon ?? "questionmark.circle")
                .foregroundStyle(Color(hex: category?.color) ?? .secondary)
                .frame(width: 28)
            VStack(alignment: .leading) {
                Text(transaction.note ?? transaction.merchant ?? categoryName(key: category?.systemKey, custom: category?.name))
                Text(transaction.occurredAt, style: .date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if transaction.needsReview {
                    Label { Text(l: "review.badge") } icon: { Image(systemName: "exclamationmark.circle") }
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Text(transaction.money?.formatted() ?? "")
                .monospacedDigit()
                .foregroundStyle(transaction.kind == .income ? .green : .primary)
        }
    }
}

extension Color {
    /// "#F97316" -> Color. Returns nil for anything else.
    init?(hex: String?) {
        guard let hex, hex.hasPrefix("#"), hex.count == 7, let v = UInt32(hex.dropFirst(), radix: 16) else {
            return nil
        }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
