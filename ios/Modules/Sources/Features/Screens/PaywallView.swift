import SwiftUI

/// Placeholder. RevenueCat's SDK and paywall arrive in week 7, after the owner sets up
/// the RevenueCat project and App Store products (docs/manual-steps.md).
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label { Text(l: "paywall.title") } icon: { Image(systemName: "star.circle") }
            } description: {
                Text(l: "paywall.placeholder")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.close") }
                }
            }
        }
    }
}
