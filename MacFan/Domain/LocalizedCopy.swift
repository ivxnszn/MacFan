import Foundation

/// Locale-aware lookup for user-facing copy. The in-app language preference
/// wins over the process language so Settings can switch French and English
/// without relaunching. Missing catalog entries fall back to the English key.
enum LocalizedCopy {
    static var locale: Locale {
        switch UserDefaults.standard.string(forKey: "macfan.language") {
        case "english": Locale(identifier: "en")
        case "french": Locale(identifier: "fr")
        default: .autoupdatingCurrent
        }
    }

    static func text(_ key: String) -> String {
        // Linux Foundation used by CI does not expose String Catalog lookup.
        // The English key is the source string, so returning it keeps tests honest.
        #if canImport(Darwin)
        String(localized: String.LocalizationValue(key), locale: locale)
        #else
        key
        #endif
    }
}
