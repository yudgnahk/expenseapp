import AppLock
import SwiftUI

/// Dots and number keys of the app's own, so the PIN never passes through a keyboard.
struct PINPad<Extra: View>: View {
    let title: LocalizedStringKey
    var message: String?
    /// Shown in the free corner of the keypad when set.
    var biometry = Biometry.none
    var onBiometry: () -> Void = {}
    let onFull: (String) -> Void
    @ViewBuilder var extra: Extra
    @State private var digits = ""

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text(l: title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            HStack(spacing: 16) {
                ForEach(0..<AppLock.pinLength, id: \.self) { i in
                    Circle()
                        .strokeBorder(.primary, lineWidth: 1.5)
                        .background(Circle().fill(i < digits.count ? AnyShapeStyle(.primary) : AnyShapeStyle(.clear)))
                        .frame(width: 14, height: 14)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(String(format: L("lock.digits"), digits.count, AppLock.pinLength)))
            Text(verbatim: message ?? " ")
                .font(.subheadline)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
            Spacer()
            keys
            extra
        }
        .padding(24)
        .frame(maxWidth: 420)
    }

    private var keys: some View {
        Grid(horizontalSpacing: 20, verticalSpacing: 14) {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                GridRow { ForEach(row, id: \.self, content: digit) }
            }
            GridRow {
                if let icon = biometry.icon, let name = biometry.name {
                    key { onBiometry() } label: { Image(systemName: icon).accessibilityLabel(Text(verbatim: name)) }
                } else {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                digit(0)
                key { digits = String(digits.dropLast()) } label: {
                    Image(systemName: "delete.left").accessibilityLabel(Text(l: "entry.backspace"))
                }
            }
        }
    }

    private func digit(_ d: Int) -> some View {
        key {
            digits += String(d)
            guard digits.count == AppLock.pinLength else { return }
            let pin = digits
            digits = ""
            onFull(pin)
        } label: {
            Text(d, format: .number)
        }
    }

    private func key(_ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .font(.title)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(.quaternary, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Asks for a new PIN twice.
struct NewPINPad: View {
    /// Offered once saving has failed.
    var onTurnOff: (() -> Void)?
    /// Throws when the PIN could not be saved.
    let onDone: (String) throws -> Void
    @State private var first: String?
    @State private var message: String?
    @State private var hasFailed = false

    var body: some View {
        PINPad(title: first == nil ? "lock.new" : "lock.repeat", message: message) { pin in
            message = nil
            guard let chosen = first else {
                first = pin
                return
            }
            first = nil
            guard pin == chosen else {
                message = L("lock.mismatch")
                return
            }
            do {
                try onDone(pin)
            } catch {
                message = L("lock.notSaved")
                hasFailed = true
            }
        } extra: {
            if hasFailed, let onTurnOff {
                Button(action: onTurnOff) { Text(l: "lock.turnOff") }.font(.subheadline)
            }
        }
    }
}

extension AppLock.Answer {
    /// What to tell the user; nil when the PIN was right.
    var message: String? {
        switch self {
        case .right: nil
        case .wrong: L("lock.wrong")
        case .wait(let until): String(format: L("lock.wait"), until.formatted(date: .omitted, time: .standard))
        case .unavailable: L("lock.unavailable")
        }
    }
}

extension Biometry {
    /// Apple's names, the same in every language.
    var name: String? {
        switch self {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .none: nil
        }
    }

    var icon: String? {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .none: nil
        }
    }
}
