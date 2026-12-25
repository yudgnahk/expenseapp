import AutoLog
import Core
import Foundation
import ImageReading
import Observation
import OnDeviceParser
import PhotosUI
import SwiftUI

/// What was found in the chosen image. Kept outside the form, whose rows iOS may drop while they are scrolled away.
@MainActor
@Observable
final class PhotoLog {
    private(set) var photo: PhotosPickerItem?
    private(set) var isReading = false
    var isSaving = false
    var message: LocalizedStringKey?
    private(set) var isReceipt = false
    var picks: [Pick] = []
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// One payment, with what the user changed.
    struct Pick: Identifiable {
        let item: ImageScan.Item
        var isOn: Bool
        var money: Money?
        /// Set while the user types a figure that the image does not offer.
        var typed: String?
        var name: String
        var date: Date

        var id: Int { item.id }

        init(_ item: ImageScan.Item) {
            self.item = item
            money = item.payment.money
            name = item.payment.payee ?? ""
            date = item.payment.moment.date
            isOn = item.payment.isClear && item.match == .new
        }

        var payment: ImagePayment {
            var payment = item.payment
            payment.money = money
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            payment.payee = name.isEmpty ? nil : name
            payment.moment.date = date
            return payment
        }
    }

    func choose(_ photo: PhotosPickerItem?, model: AppModel) {
        guard let photo else { return }
        reading?.cancel()
        self.photo = photo
        isReading = true
        message = nil
        picks = []
        reading = Task {
            let data = try? await photo.loadTransferable(type: Data.self)
            let result = if let data { await model.readPhoto(data) } else { AppModel.PhotoReading.unreadable }
            // Another image has taken over meanwhile.
            guard !Task.isCancelled else { return }
            isReading = false
            switch result {
            case .found(let scan): show(scan)
            case .nothing: message = "photo.nothing"
            case .oneTimeCode: message = "photo.oneTimeCode"
            case .unreadable: message = "photo.unreadable"
            }
        }
    }

    /// Takes over what the screenshot shortcut found. False when nothing waits.
    func takeWaitingScan() -> Bool {
        guard let scan = ScanInbox.shared.scan else { return false }
        ScanInbox.shared.clear()
        reading?.cancel()
        photo = nil
        isReading = false
        message = nil
        show(scan)
        return true
    }

    private func show(_ scan: ImageScan) {
        isReceipt = scan.isReceipt
        picks = scan.items.map(Pick.init)
    }
}

/// Logs from a photo or a screenshot: pick an image, check what was found, choose what to log.
/// Lives inside the form of `LogSheet`.
struct PhotoLogView: View {
    @Bindable var model: AppModel
    @Bindable var log: PhotoLog
    let onLogged: () -> Void

    private var chosen: [ImagePayment] { log.picks.filter { $0.isOn && $0.money != nil }.map(\.payment) }

    var body: some View {
        Group {
            Section {
                PhotosPicker(selection: Binding(get: { log.photo }, set: { log.choose($0, model: model) }), matching: .images) {
                    Label {
                        Text(l: log.picks.isEmpty ? "photo.pick" : "photo.pickAnother")
                    } icon: {
                        Image(systemName: "photo.on.rectangle")
                    }
                }
                .disabled(log.isReading || log.isSaving)
                if log.isReading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(l: "photo.reading").foregroundStyle(.secondary)
                    }
                }
                if let message = log.message { Text(l: message).foregroundStyle(.secondary) }
            } footer: {
                if log.picks.isEmpty { Text(l: "photo.privacy") }
            }

            if log.picks.isEmpty {
                Section {
                    NavigationLink { ScreenLogSetupView() } label: { Text(l: "screenLog.title") }
                } footer: {
                    Text(l: "photo.shortcutHint")
                }
            } else {
                Section {
                    ForEach($log.picks) { $pick in PickRow(pick: $pick, showsDatePicker: log.picks.count == 1) }
                } header: {
                    Text(l: log.picks.count == 1 ? "photo.check" : "photo.choose")
                }
                Section {
                    Button(action: save) {
                        Text(chosen.count > 1 ? String(format: L("photo.logMany"), chosen.count) : L("photo.logOne"))
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(chosen.isEmpty || log.isSaving || log.isReading)
                }
            }
        }
    }

    private func save() {
        log.isSaving = true
        Task {
            if await model.log(chosen, isReceipt: log.isReceipt) {
                onLogged()
            } else {
                log.message = "photo.notSaved"
                log.isSaving = false
            }
        }
    }
}

private struct PickRow: View {
    @Binding var pick: PhotoLog.Pick
    let showsDatePicker: Bool

    private var payment: ImagePayment { pick.item.payment }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if payment.direction == .received { Text(l: "resolve.kind.received").font(.caption).foregroundStyle(.green) }
                amountMenu
                Spacer()
                // The amount menu stays outside, so that it works while there is no amount to switch on.
                Toggle(isOn: $pick.isOn) { Text(l: "photo.logOne") }.labelsHidden().disabled(pick.money == nil)
            }
            if pick.typed != nil { amountField }
            TextField(text: $pick.name) { Text(l: "photo.name") }.font(.subheadline)
            if showsDatePicker {
                DatePicker(selection: $pick.date, in: ...max(pick.date, Date())) { Text(l: "photo.date") }.font(.subheadline)
            } else {
                Text(pick.date, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(remarks, id: \.self) { key in
                Label { Text(l: LocalizedStringKey(key)) } icon: { Image(systemName: "exclamationmark.circle") }
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var amountMenu: some View {
        Menu {
            ForEach(payment.choices, id: \.self) { money in
                Button { choose(money) } label: { Text(money.formatted()) }
            }
            Button {
                // The figure being replaced must not be logged while the field is still empty.
                pick.typed = ""
                pick.money = nil
                pick.isOn = false
            } label: { Text(l: "photo.otherAmount") }
        } label: {
            HStack(spacing: 4) {
                Text(pick.money?.formatted() ?? L("photo.pickAmount")).font(.headline)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
        }
    }

    private var amountField: some View {
        TextField(text: Binding(get: { pick.typed ?? "" }, set: { text in
            pick.typed = text
            let currency = payment.choices.first?.currency ?? .vnd
            // "1 250 000" is one figure here, and two figures are none.
            let joined = text.replacingOccurrences(of: #"(?<=[0-9])\s+(?=[0-9]{3}(?![0-9]))"#, with: "", options: .regularExpression)
            let found = AmountParser.findAll(in: joined, defaultCurrency: currency)
            pick.money = found.count == 1 ? found.first.flatMap { $0.money.minor > 0 ? $0.money : nil } : nil
            pick.isOn = pick.money != nil && pick.item.match(for: pick.money) == .new
        })) { Text(l: "resolve.amount") }
        #if os(iOS)
        .keyboardType(.numbersAndPunctuation)
        #endif
    }

    private func choose(_ money: Money) {
        pick.typed = nil
        pick.money = money
        pick.isOn = pick.item.match(for: money) == .new
    }

    /// Catalog keys of what the user should know before logging this one.
    private var remarks: [String] {
        var keys: [String] = []
        switch pick.item.match(for: pick.money) {
        case .logged: keys.append("photo.logged")
        case .maybeLogged: keys.append("photo.maybeLogged")
        case .new: break
        }
        if payment.doubts.contains(.severalAmounts) { keys.append("photo.severalAmounts") }
        if payment.doubts.contains(.notCompleted) { keys.append("photo.notCompleted") }
        if payment.doubts.contains(.ownMoney) { keys.append("photo.ownMoney") }
        if payment.doubts.contains(.unsure) { keys.append("photo.unsure") }
        if payment.moment.precision == .unknown { keys.append("photo.noDate") }
        return keys
    }
}
