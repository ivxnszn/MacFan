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
        // `String(localized:locale:)` uses the locale for interpolation only.
        // Catalog lookup follows the process language, so an in-app French
        // choice must read the matching `.lproj` bundle.
        let language = languageCode(for: locale)
        if let localized = cachedBundle(for: language) {
            return localized.localizedString(forKey: key, value: key, table: nil)
        }
        return key
        #else
        key
        #endif
    }

    /// Formats a catalog string after the in-app language lookup.
    /// `Text(someString)` does not localize, so interpolated labels must
    /// resolve the format here before they reach the view.
    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: locale, arguments: arguments)
    }

    #if canImport(Darwin)
    private static func languageCode(for locale: Locale) -> String {
        let identifier = locale.identifier.lowercased()
        if identifier.hasPrefix("fr") { return "fr" }
        if identifier.hasPrefix("en") { return "en" }
        return locale.language.languageCode?.identifier ?? "en"
    }

    private static let bundleLock = NSLock()
    nonisolated(unsafe) private static var cachedLanguage: String?
    nonisolated(unsafe) private static var cachedLocalization: Bundle?

    private static func cachedBundle(for language: String) -> Bundle? {
        bundleLock.lock()
        defer { bundleLock.unlock() }
        if cachedLanguage == language, let cachedLocalization {
            return cachedLocalization
        }
        var bundles = [Bundle.main]
        if let app = Bundle(identifier: "local.macfan") {
            bundles.append(app)
        }
        for bundle in bundles {
            if let path = bundle.path(forResource: language, ofType: "lproj"),
               let localized = Bundle(path: path) {
                cachedLanguage = language
                cachedLocalization = localized
                return localized
            }
        }
        cachedLanguage = language
        cachedLocalization = nil
        return nil
    }
    #endif
}
