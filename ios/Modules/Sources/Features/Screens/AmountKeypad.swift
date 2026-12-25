import Core
import SwiftUI

/// Large number keys at the bottom of the screen, within reach of a thumb.
struct AmountKeypad: View {
    @Binding var amount: AmountInput
    let close: () -> Void
    @Environment(\.locale) private var locale

    private var rows: [[AmountInput.Key]] {
        let last: AmountInput.Key = amount.currency.exponent == 0 ? .thousand : .separator
        return [
            [.digit(1), .digit(2), .digit(3)], [.digit(4), .digit(5), .digit(6)],
            [.digit(7), .digit(8), .digit(9)], [last, .digit(0), .backspace],
        ]
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Spacer()
                Button(action: close) { Text(l: "common.done") }
            }
            .padding(.horizontal, 8)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(rows, id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self) { key in
                            Button { amount.press(key) } label: {
                                label(key)
                                    .font(.title2)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(.quaternary, in: .rect(cornerRadius: 10))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(.bar)
    }

    @ViewBuilder private func label(_ key: AmountInput.Key) -> some View {
        switch key {
        case .digit(let d): Text(d, format: .number)
        case .thousand: Text(verbatim: "000")
        case .separator: Text(verbatim: locale.decimalSeparator ?? ".")
        case .backspace: Image(systemName: "delete.left").accessibilityLabel(Text(l: "entry.backspace"))
        }
    }
}

extension View {
    /// Shows the keypad under a form while its amount is being typed.
    func amountKeypad(_ amount: Binding<AmountInput>, isShown: Bool, close: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isShown { AmountKeypad(amount: amount, close: close) }
        }
    }
}
