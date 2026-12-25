import Foundation
import SwiftUI

// Every user-facing string lives in Resources/Localizable.xcstrings with English
// and Vietnamese. Use semantic keys ("overview.title"), never the English text as key.

/// A localized string from this module's String Catalog.
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}

extension Text {
    /// `Text(l: "overview.title")` looks the key up in this module's catalog.
    init(l key: LocalizedStringKey) {
        self.init(key, bundle: .module)
    }
}

/// The display name of a built-in category, e.g. "coffee" -> "Cà phê".
func categoryName(key: String?, custom: String?) -> String {
    if let custom, !custom.isEmpty { return custom }
    guard let key else { return L("category.other") }
    // Joined with +, because an interpolated literal would look up the key "category.%@".
    return String(localized: String.LocalizationValue("category." + key), bundle: .module)
}
