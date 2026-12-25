import BankNotifications
import Core
import OnDeviceParser
import Persistence
import SwiftUI

/// Notifications the app could not read, and those it left out in the last 30 days.
struct NotificationInboxView: View {
    @Bindable var model: AppModel
    @State private var ignored: [InboxRecord] = []
    @State private var selected: InboxRecord?

    var body: some View {
        List {
            Section {
                if model.unclearNotifications.isEmpty { Text(l: "inbox.empty").foregroundStyle(.secondary) }
                ForEach(model.unclearNotifications, id: \.id) { row($0) }
            } header: {
                Text(l: "inbox.unclear")
            }
            Section {
                ForEach(ignored, id: \.id) { row($0) }
            } header: {
                Text(l: "inbox.ignored")
            } footer: {
                Text(l: "inbox.ignored.footer")
            }
        }
        .navigationTitle(Text(l: "inbox.title"))
        .task(id: model.unclearNotifications) { ignored = await model.ignoredNotifications() }
        .sheet(item: $selected) { item in
            ResolveNotificationView(model: model, row: item) {
                Task { ignored = await model.ignoredNotifications() }
            }
        }
    }

    private func row(_ item: InboxRecord) -> some View {
        Button { selected = item } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.app).font(.caption).foregroundStyle(.secondary)
                Text(item.fullText).lineLimit(3)
                HStack {
                    Text(item.receivedAt, format: .dateTime.day().month().hour().minute())
                    if let key = item.reasonKey { Text(l: key) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}

extension InboxRecord {
    var fullText: String { [title, subtitle, body].filter { !$0.isEmpty }.joined(separator: "\n") }

    var reasonKey: LocalizedStringKey? {
        switch reason {
        case NotificationReading.IgnoreReason.promotion.rawValue: "inbox.reason.promotion"
        case NotificationReading.IgnoreReason.notice.rawValue: "inbox.reason.notice"
        case NotificationReading.IgnoreReason.failedPayment.rawValue: "inbox.reason.failedPayment"
        case "repeated": "inbox.reason.repeated"
        case "cardPayment": "inbox.reason.cardPayment"
        case "byUser": "inbox.reason.byUser"
        default: nil
        }
    }
}

/// The user says what a notification means.
struct ResolveNotificationView: View {
    private enum Kind: String, CaseIterable, Identifiable {
        case spent, received, statement, payment
        var id: String { rawValue }
        // Built as a String first: a key literal with an interpolation would look up "resolve.kind.%@".
        var label: LocalizedStringKey { LocalizedStringKey("resolve.kind." + rawValue) }
    }

    @Bindable var model: AppModel
    let row: InboxRecord
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind = Kind.spent
    @State private var amount = ""
    @State private var merchant = ""
    @State private var last4 = ""
    @State private var dueDate = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(row.fullText).textSelection(.enabled) } header: { Text(row.app) }
                Section {
                    Picker(selection: $kind) {
                        ForEach(Kind.allCases) { Text(l: $0.label).tag($0) }
                    } label: { Text(l: "resolve.kind") }
                    TextField(text: $amount) { Text(l: "resolve.amount") }
                    if kind == .spent {
                        TextField(text: $merchant) { Text(l: "resolve.merchant") }
                    }
                    if kind == .statement || kind == .payment {
                        TextField(text: $last4) { Text(l: "resolve.last4") }
                    }
                    if kind == .statement {
                        DatePicker(selection: $dueDate, displayedComponents: .date) { Text(l: "resolve.dueDate") }
                    }
                }
                if row.state == .unclear {
                    Section {
                        Button(role: .destructive) { save(.ignored(.notice)) } label: { Text(l: "resolve.ignore") }
                    }
                }
            }
            .navigationTitle(Text(l: "resolve.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Text(l: "common.cancel") } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { if let reading { save(reading) } } label: { Text(l: "common.save") }.disabled(reading == nil)
                }
            }
            .onAppear {
                // Not the text's first number, which is often an account or a date.
                amount = RuleReader(defaultCurrency: model.primaryCurrency).amount(in: row.fullText)?.formatted() ?? ""
            }
        }
    }

    private func amounts(in text: String) -> [Money] {
        AmountParser.findAll(in: text, defaultCurrency: model.primaryCurrency).map(\.money)
    }

    private var reading: NotificationReading? {
        guard let money = amounts(in: amount).first, money.minor > 0 else { return nil }
        let digits = String(last4.filter(\.isNumber).suffix(4))
        let card = digits.count == 4 ? digits : nil
        switch kind {
        case .spent:
            let shop = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            return .transaction(NotifiedTransaction(direction: .spent, money: money, merchant: shop.isEmpty ? nil : shop,
                                                    occurredAt: row.receivedAt))
        case .received:
            return .transaction(NotifiedTransaction(direction: .received, money: money, occurredAt: row.receivedAt))
        case .statement:
            return .statement(CardStatement(last4: card, balance: money, minimum: nil, statementDate: nil,
                                            dueDate: CalendarDay(dueDate, in: .current)))
        case .payment:
            return .cardPayment(CardPayment(last4: card, money: money))
        }
    }

    private func save(_ reading: NotificationReading) {
        Task {
            await model.resolve(row, as: reading)
            onDone()
            dismiss()
        }
    }
}
