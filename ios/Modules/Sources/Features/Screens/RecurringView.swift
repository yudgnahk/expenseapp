import AutoLog
import BankNotifications
import Core
import Persistence
import SwiftUI

/// Every cost that comes back, the nearest due day first.
struct RecurringView: View {
    @Bindable var model: AppModel
    @State private var adding = false
    @State private var remindersAreOff = false

    var body: some View {
        List {
            Section {
                ForEach(model.recurring) { RecurringLink(model: model, status: $0) }
            } footer: {
                if remindersAreOff { Text(l: "autolog.reminders.refused") }
            }
        }
        .overlay {
            if model.recurring.isEmpty {
                ContentUnavailableView {
                    Text(l: "recurring.empty")
                } description: {
                    Text(l: "recurring.empty.body")
                } actions: {
                    Button { adding = true } label: { Text(l: "recurring.add") }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(Text(l: "recurring.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label { Text(l: "recurring.add") } icon: { Image(systemName: "plus") } }
            }
        }
        .sheet(isPresented: $adding) { RecurringEditor(model: model) }
        .task(id: model.recurring) {
            guard model.recurring.contains(where: { $0.item.remindDaysBefore != nil }) else { return remindersAreOff = false }
            remindersAreOff = !(await CardReminderScheduler.isAllowed())
        }
    }
}

/// A row that opens one item.
struct RecurringLink: View {
    @Bindable var model: AppModel
    let status: RecurringStatus

    var body: some View {
        NavigationLink { RecurringItemView(model: model, id: status.id) } label: {
            let category = model.category(for: status.item.categoryId)
            HStack {
                Image(systemName: category?.icon ?? "arrow.triangle.2.circlepath")
                    .foregroundStyle(Color(hex: category?.color) ?? .secondary)
                    .frame(width: 28)
                VStack(alignment: .leading) {
                    Text(verbatim: status.item.name)
                    if let due = status.due { DueText(due: due).font(.caption) }
                }
                Spacer()
                Text(verbatim: status.item.money?.formatted() ?? "").monospacedDigit()
            }
        }
    }
}

private struct DueText: View {
    let due: CalendarDay

    var body: some View {
        let date = due.displayDate.formatted(.dateTime.day().month())
        Text(verbatim: String(format: L(due.isPast ? "recurring.late" : "recurring.due"), date))
            .foregroundStyle(due.isPast ? .red : .secondary)
    }
}

/// On Overview: the way to the list, and what comes next.
struct RecurringSection: View {
    @Bindable var model: AppModel

    var body: some View {
        Section {
            NavigationLink { RecurringView(model: model) } label: {
                LabeledContent {
                    if let next = model.recurring.first, let due = next.due {
                        Text(verbatim: "\(next.item.name), \(due.displayDate.formatted(.dateTime.day().month()))").lineLimit(1)
                    }
                } label: {
                    Text(l: "recurring.title")
                }
            }
        }
    }
}

/// One item: what is still to pay, and what has been paid.
struct RecurringItemView: View {
    private struct Paying: Identifiable {
        let due: CalendarDay
        var id: CalendarDay { due }
    }

    @Bindable var model: AppModel
    let id: UUID
    @State private var payments: [RecurringPayment] = []
    @State private var paying: Paying?
    @State private var editing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let status { content(status) }
        }
        .navigationTitle(Text(verbatim: status?.item.name ?? ""))
        .toolbar {
            if status != nil {
                ToolbarItem(placement: .primaryAction) { Button { editing = true } label: { Text(l: "recurring.edit") } }
            }
        }
        .task(id: model.recurring) { await loadPayments() }
        .sheet(item: $paying) { paying in
            if let item = status?.item { RecurringPaySheet(model: model, item: item, due: paying.due) }
        }
        .sheet(isPresented: $editing) {
            if let status { RecurringEditor(model: model, status: status) { dismiss() } }
        }
    }

    private var status: RecurringStatus? { model.recurring.first { $0.id == id } }

    private func loadPayments() async {
        guard let item = status?.item else { return }
        payments = await model.payments(of: item)
    }

    /// An old day is in none of the statuses, so nothing else would reload the history.
    private func reopen(_ item: RecurringItemRecord, due: CalendarDay) {
        Task {
            await model.reopen(item, due: due)
            await loadPayments()
        }
    }

    @ViewBuilder private func content(_ status: RecurringStatus) -> some View {
        let item = status.item
        Section {
            LabeledContent { Text(verbatim: item.money?.formatted() ?? "").monospacedDigit() } label: { Text(l: "entry.amount") }
            LabeledContent { Text(verbatim: item.repeatText) } label: { Text(l: "recurring.repeats") }
        }
        Section {
            ForEach(status.overdue + [status.next].compactMap { $0 }, id: \.self) { due in
                VStack(alignment: .leading, spacing: 8) {
                    DueText(due: due)
                    HStack {
                        Button { paying = Paying(due: due) } label: { Text(l: "recurring.markPaid") }
                            .buttonStyle(.borderedProminent)
                        Button { Task { await model.skip(item, due: due) } } label: { Text(l: "recurring.skip") }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text(l: "recurring.toPay")
        } footer: {
            Text(l: "recurring.toPay.footer")
        }
        if !payments.isEmpty {
            Section {
                ForEach(payments) { payment in
                    if let due = payment.dueDay { row(payment, due: due, item: item) }
                }
            } header: {
                Text(l: "recurring.history")
            }
        }
    }

    private func row(_ payment: RecurringPayment, due: CalendarDay, item: RecurringItemRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(due.displayDate, format: .dateTime.day().month().year())
                Spacer()
                Text(verbatim: payment.transaction.map { $0.money?.formatted() ?? "" } ?? L("recurring.skipped")).monospacedDigit()
            }
            if let entry = payment.transaction {
                Text(verbatim: String(format: L("recurring.paidWith"), entry.note ?? entry.merchant ?? L("history.uncategorized"),
                                      entry.occurredAt.formatted(.dateTime.day().month())))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button { reopen(item, due: due) } label: {
                Text(l: payment.transaction == nil ? "common.undo" : "recurring.notThis")
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
    }
}
