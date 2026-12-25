import SwiftUI

/// How to make the shortcut that logs the screen with a double tap on the back of the phone.
/// Shortcuts has no way for an app to make it, and only the user can choose what starts it.
struct ScreenLogSetupView: View {
    private static let newShortcut = URL(string: "shortcuts://create-shortcut")
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section { Text(l: "screenLog.intro") }
            Section {
                steps(["screenLog.make.new", "screenLog.make.capture", "screenLog.make.log", "screenLog.make.name"])
                Button {
                    if let url = Self.newShortcut { openURL(url) }
                } label: { Text(l: "autolog.openShortcuts") }
            } header: {
                Text(l: "screenLog.make.title")
            }
            Section {
                steps(["screenLog.start.settings", "screenLog.start.choose"])
            } header: {
                Text(l: "screenLog.start.title")
            } footer: {
                Text(l: "screenLog.start.button")
            }
            Section {
                steps(["screenLog.use.open", "screenLog.use.allow", "screenLog.use.result"])
            } header: {
                Text(l: "screenLog.use.title")
            }
            Section { Text(l: "screenLog.privacy").font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle(Text(l: "screenLog.title"))
    }

    private func steps(_ keys: [String]) -> some View {
        ForEach(Array(keys.enumerated()), id: \.element) { index, key in
            Label { Text(l: LocalizedStringKey(key)) } icon: { Image(systemName: "\(index + 1).circle.fill") }
        }
    }
}

#Preview {
    NavigationStack { ScreenLogSetupView() }
}
