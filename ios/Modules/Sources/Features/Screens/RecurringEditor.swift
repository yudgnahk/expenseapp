import AutoLog
import BankNotifications
import Core
import Persistence
import SwiftUI

/// Adds, changes or removes one recurring cost.
struct RecurringEditor: View {
    let model: AppModel
    private let item: RecurringItemRecord?
    /// Late days that a new schedule would drop.
    private let overdue: [CalendarDay]
    private let onDelete: () -> Void
    /// The due day shown when the sheet opened.
    @State private var firstDate: Date
    @State private var name: String
    @State private var amount: AmountInput
    @State private var categoryId: UUID?
    @State private var paymentMethodId: UUID?
    @State private var unit: RecurringUnit
    @State private var every: Int
    @State private var date: Date
    @State private var remindDaysBefore: Int?
    @State private var isTypingAmount = false
    @State private var askingToDelete = false
    @State private var failed = false
    @State private var isSaving = false
    @FocusState private var isNaming: Bool
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, status: RecurringStatus? = nil, onDelete: @escaping () -> Void = {}) {
        self.model = model
        self.onDelete = onDelete
        let item = status?.item
        self.item = item
        overdue = status?.overdue ?? []
        let firstDate = status?.next?.displayDate ?? Date()
        _firstDate = State(initialValue: firstDate)
        _date = State(initialValue: firstDate)
        _name = State(initialValue: item?.name ?? "")
        _amount = State(initialValue: item?.money.map { AmountInput($0) } ?? AmountInput(currency: model.primaryCurrency))
        _categoryId = State(initialValue: item?.categoryId)
        _paymentMethodId = State(initialValue: item?.paymentMethodId)
        _unit = State(initialValue: item?.unit ?? .month)
        _every = State(initialValue: item?.every ?? 1)
        _remindDaysBefore = State(initialValue: item == nil ? 1 : item?.remindDaysBefore)
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed { Text(l: "common.notSaved").foregroundStyle(.red) }
                Section {
                    TextField(text: $name) { Text(l: "recurring.name") }
                        .focused($isNaming)
                        .onChange(of: isNaming) { _, isOn in if isOn { isTypingAmount = false } }
                    AmountRow(amount: $amount) {
                        isNaming = false
                        isTypingAmount = true
                    }
                } footer: {
                    Text(l: "recurring.name.footer")
                }
                schedule
                details
                if item != nil {
                    Section {
                        Button(role: .destructive) { askingToDelete = true } label: { Text(l: "recurring.delete") }
                    }
                }
            }
            .amountKeypad($amount, isShown: isTypingAmount) { isTypingAmount = false }
            .navigationTitle(Text(l: item == nil ? "recurring.add" : "recurring.edit"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { Text(l: "common.save") }.disabled(cleanName.isEmpty || amount.money == nil || isSaving)
                }
            }
            .confirmationDialog(Text(l: "recurring.delete.question"), isPresented: $askingToDelete, titleVisibility: .visible) {
                Button(role: .destructive, action: delete) { Text(l: "common.delete") }
            } message: {
                Text(l: "recurring.delete.body")
            }
        }
    }

    private var schedule: some View {
        Section {
            Picker(selection: $unit) {
                Text(l: "recurring.unit.week").tag(RecurringUnit.week)
                Text(l: "recurring.unit.month").tag(RecurringUnit.month)
                Text(l: "recurring.unit.year").tag(RecurringUnit.year)
            } label: {
                Text(l: "recurring.repeats")
            }
            .pickerStyle(.segmented)
            Stepper(value: $every, in: 1...24) { Text(verbatim: RecurringItemRecord.repeatText(unit, every: every)) }
            DatePicker(selection: $date, in: dates, displayedComponents: .date) { Text(l: "recurring.nextDue") }
            if scheduleChanged, !overdue.isEmpty {
                Text(verbatim: String(format: L("recurring.dropsOverdue"), overdue.count)).font(.footnote).foregroundStyle(.red)
            }
            Picker(selection: $remindDaysBefore) {
                Text(l: "recurring.remind.none").tag(Int?.none)
                Text(l: "recurring.remind.sameDay").tag(Optional(0))
                ForEach([1, 3, 7], id: \.self) { Text(verbatim: String(format: L("recurring.remind.before"), $0)).tag(Optional($0)) }
            } label: {
                Text(l: "recurring.remind")
            }
        } footer: {
            Text(l: "recurring.remind.footer")
        }
    }

    private var details: some View {
        Section {
            Picker(selection: $categoryId) {
                Text(l: "history.uncategorized").tag(UUID?.none)
                ForEach(model.categories.filter { $0.kind == .expense }, id: \.id) { category in
                    Text(verbatim: categoryName(key: category.systemKey, custom: category.name)).tag(Optional(category.id))
                }
            } label: {
                Text(l: "entry.category")
            }
            Picker(selection: $paymentMethodId) {
                Text(l: "wallet.none").tag(UUID?.none)
                if let paymentMethodId, !model.paymentMethods.contains(where: { $0.id == paymentMethodId }) {
                    Text(l: "wallet.deleted").tag(Optional(paymentMethodId))
                }
                ForEach(model.paymentMethods, id: \.id) { Text(verbatim: $0.title).tag(Optional($0.id)) }
            } label: {
                Text(l: "entry.wallet")
            }
        }
    }

    /// Up to the last day a `CalendarDay` can hold.
    private var dates: ClosedRange<Date> {
        let start = min(firstDate, Date().addingTimeInterval(-366 * 86_400))
        return start...max(firstDate, CalendarDay("2099-12-31")?.displayDate ?? firstDate)
    }

    private var scheduleChanged: Bool {
        guard let item else { return false }
        return unit != item.unit || every != item.every || CalendarDay(date, in: .current) != CalendarDay(firstDate, in: .current)
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard let money = amount.money else { return }
        let day = CalendarDay(date, in: .current).description
        var saved = item ?? RecurringItemRecord(name: cleanName, money: money, startDay: day)
        // An untouched schedule keeps its first day: one that began on the 31st must not move to the 28th.
        if scheduleChanged { saved.startDay = day }
        saved.name = cleanName
        saved.amountMinor = money.minor
        saved.currency = money.currency.code
        saved.categoryId = categoryId
        saved.paymentMethodId = paymentMethodId
        saved.unit = unit
        saved.every = every
        saved.remindDaysBefore = remindDaysBefore
        isSaving = true
        Task { [saved] in
            failed = !(await model.save(saved))
            guard !failed else {
                isSaving = false
                return
            }
            if remindDaysBefore != nil, await CardReminderScheduler.requestPermission() { await model.scheduleReminders() }
            dismiss()
        }
    }

    private func delete() {
        guard let item else { return }
        isSaving = true
        Task {
            failed = !(await model.delete(item))
            guard !failed else {
                isSaving = false
                return
            }
            dismiss()
            onDelete()
        }
    }
}
