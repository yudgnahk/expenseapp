import AutoLog
import Persistence
import SwiftUI

/// Card statements still to pay, from notifications.
struct CardsView: View {
    @Bindable var model: AppModel
    @State private var justPaid: OpenStatement?

    var body: some View {
        List(model.openStatements) { item in
            VStack(alignment: .leading, spacing: 8) {
                CardDueRow(item: item)
                if item.statement.needsReview {
                    Text(l: "cards.unconfirmed").font(.footnote).foregroundStyle(.orange)
                    Button { Task { await model.confirm(item) } } label: { Text(l: "review.correct") }
                        .buttonStyle(.bordered)
                }
                Button { Task { await model.setPaid(true, item); justPaid = item } } label: { Text(l: "cards.markPaid") }
                    .buttonStyle(.bordered)
            }
            .swipeActions {
                Button(role: .destructive) { Task { await model.delete(item) } } label: { Text(l: "common.delete") }
            }
        }
        .overlay {
            if model.openStatements.isEmpty { ContentUnavailableView { Text(l: "cards.empty") } }
        }
        .safeAreaInset(edge: .bottom) {
            if let item = justPaid {
                HStack {
                    Text(String(format: L("cards.justPaid"), item.displayName))
                    Spacer()
                    Button { Task { await model.setPaid(false, item); justPaid = nil } } label: { Text(l: "common.undo") }
                }
                .padding()
                .background(.regularMaterial)
            }
        }
        .navigationTitle(Text(l: "cards.title"))
    }
}

struct CardDueRow: View {
    let item: OpenStatement

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(item.displayName)
                Spacer()
                if let due = item.dueDate {
                    Text(due, format: .dateTime.day().month())
                        .foregroundStyle(item.isOverdue ? .red : .secondary)
                }
            }
            Text(item.amountText).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            if item.isOverdue { Text(l: "cards.overdue").font(.caption).foregroundStyle(.red) }
        }
    }
}

/// On Overview, only when something waits for the user.
struct AttentionSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let bills = model.recurring.filter(\.isPressing)
        if !model.openStatements.isEmpty || !model.unclearNotifications.isEmpty || !bills.isEmpty {
            Section {
                ForEach(model.openStatements.prefix(3)) { item in
                    NavigationLink { CardsView(model: model) } label: { CardDueRow(item: item) }
                }
                ForEach(bills.prefix(3)) { RecurringLink(model: model, status: $0) }
                if !model.unclearNotifications.isEmpty {
                    NavigationLink { NotificationInboxView(model: model) } label: {
                        Label { Text(String(format: L("inbox.count"), model.unclearNotifications.count)) } icon: {
                            Image(systemName: "questionmark.bubble")
                        }
                    }
                }
            } header: {
                Text(l: "attention.header")
            }
        }
    }
}
