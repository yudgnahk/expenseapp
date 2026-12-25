import AppLock
import SwiftUI

/// Settings of the app lock.
struct AppLockView: View {
    @Bindable var lock: AppLock
    @State private var asking: PINSheet.Purpose?
    @State private var biometry = Biometry.none

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { lock.isOn }, set: { asking = $0 ? .turnOn : .turnOff })) { Text(l: "lock.title") }
            } footer: {
                Text(l: "lock.footer")
            }
            if lock.isOn {
                Section {
                    if let name = biometry.name {
                        Toggle(isOn: Binding(get: { lock.usesBiometrics }, set: { uses in
                            Task { await lock.setUsesBiometrics(uses, reason: L("lock.reason.turnOn")) }
                        })) {
                            Text(String(format: L("lock.useBiometry"), name))
                        }
                    }
                    Picker(selection: $lock.delay) {
                        ForEach(LockDelay.allCases, id: \.self) { Text(l: $0.nameKey).tag($0) }
                    } label: {
                        Text(l: "lock.delay")
                    }
                    Button { asking = .change } label: { Text(l: "lock.change") }
                } footer: {
                    Text(l: "lock.forgot.footer")
                }
            }
        }
        .navigationTitle(Text(l: "lock.title"))
        .onAppear { biometry = lock.biometry }
        .sheet(item: $asking) { PINSheet(lock: lock, purpose: $0) }
    }
}

/// Asks for the current PIN when there is one, then does what it was opened for.
struct PINSheet: View {
    enum Purpose: Int, Identifiable {
        case turnOn, turnOff, change
        var id: Int { rawValue }
    }

    let lock: AppLock
    let purpose: Purpose
    @State private var isConfirmed: Bool
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    init(lock: AppLock, purpose: Purpose) {
        self.lock = lock
        self.purpose = purpose
        _isConfirmed = State(initialValue: purpose == .turnOn)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isConfirmed {
                    NewPINPad(onDone: save)
                } else {
                    PINPad(title: "lock.current", message: message) { pin in
                        message = lock.check(pin: pin).message
                        if message == nil { confirmed() }
                    } extra: {
                        ForgotPINButton(lock: lock, message: $message) {
                            if await lock.confirmWithPasscode(reason: L("lock.reason.forgot")) { confirmed() }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
            }
        }
    }

    private func confirmed() {
        guard purpose == .turnOff else {
            isConfirmed = true
            return
        }
        lock.turnOff()
        dismiss()
    }

    private func save(_ pin: String) throws {
        try lock.setPIN(pin)
        if purpose == .turnOn, lock.biometry != .none {
            // Offered at once: most people want Face ID, and refusing it leaves the PIN.
            Task { await lock.setUsesBiometrics(true, reason: L("lock.reason.turnOn")) }
        }
        dismiss()
    }
}

extension LockDelay {
    var nameKey: LocalizedStringKey {
        switch self {
        case .immediately: "lock.delay.immediately"
        case .oneMinute: "lock.delay.oneMinute"
        case .fiveMinutes: "lock.delay.fiveMinutes"
        }
    }
}
