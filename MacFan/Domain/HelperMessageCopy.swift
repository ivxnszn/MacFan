import Foundation

/// Helper replies stay stable English on the root daemon, which cannot read the
/// signed-in user's language. The app localizes those replies before showing them.
enum HelperMessageCopy {
    static func localized(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }

        if let exact = exact[trimmed] {
            return LocalizedCopy.text(exact)
        }
        if let match = firstInteger(in: trimmed, prefix: "The Mac is ", suffix: "°C. Use Max until it cools below 92°C.") {
            return LocalizedCopy.format(
                "The Mac is %@. Use Max until it cools below %@.",
                TemperatureUnit.current.degreesWithUnit(Double(match)),
                TemperatureUnit.current.degreesWithUnit(92)
            )
        }
        if let match = firstInteger(in: trimmed, prefix: "Preflight is disabled while the Mac is hot (", suffix: "°C).") {
            return LocalizedCopy.format(
                "The hardware check stays off while the Mac is hot (%@).",
                TemperatureUnit.current.degreesWithUnit(Double(match))
            )
        }
        if let key = captured(trimmed, prefix: "The Apple SMC key ", suffix: " is invalid.") {
            return LocalizedCopy.format("The Apple SMC key %@ is invalid.", key)
        }
        if let key = captured(trimmed, prefix: "The Apple SMC value for ", suffix: " has an unsupported format.") {
            return LocalizedCopy.format("The Apple SMC value for %@ has an unsupported format.", key)
        }
        if let parsed = firmwareRejection(trimmed) {
            return LocalizedCopy.format("Apple firmware rejected %@ (0x%@).", parsed.key, parsed.code)
        }
        if let id = firstInteger(in: trimmed, prefix: "Fan ", suffix: " reported unsafe hardware limits.") {
            return LocalizedCopy.format("Fan %d reported unsafe hardware limits.", id)
        }
        if let size = firstInteger(in: trimmed, prefix: "The Apple SMC wire structure is ", suffix: " bytes instead of 80.") {
            return LocalizedCopy.format("The Apple SMC wire structure is %d bytes instead of 80.", size)
        }
        if let code = captured(trimmed, prefix: "Apple SMC IOKit error 0x", suffix: ".") {
            return LocalizedCopy.format("Apple SMC IOKit error 0x%@.", code)
        }
        return trimmed
    }

    private static let exact: [String: String] = [
        "The helper session ended.": "The helper session ended.",
        "The helper session is no longer active.": "The helper session is no longer active.",
        "Macs Fan Control's helper is still installed. Run the replacement installer first.": "Macs Fan Control's helper is still installed. Run the replacement installer first.",
        "Macs Fan Control's helper must be removed before preflight.": "Macs Fan Control's helper must be removed before the hardware check.",
        "Experimental control verified.": "Experimental control verified.",
        "Ready for one-time hardware preflight.": "Ready for the one-time hardware check.",
        "Hardware control is already verified for this helper session.": "Hardware control is already verified for this helper session.",
        "Fan response verified and returned to macOS Auto.": "Fan response verified and returned to macOS Auto.",
        "Run the one-time hardware preflight first.": "Run the one-time hardware check first.",
        "Another fan controller is installed.": "Another fan controller is installed.",
        "Another authorized MacFan session currently owns the fans.": "Another authorized MacFan session currently owns the fans.",
        "Unsupported control mode.": "Unsupported control mode.",
        "Maximum cooling is active.": "Maximum cooling is active.",
        "Manual fan targets are active.": "Manual fan targets are active.",
        "macOS Auto control restored.": "macOS Auto control restored.",
        "The MacFan helper must run as root.": "The MacFan helper must run as root.",
        "The Apple SMC service could not be opened.": "The Apple SMC service could not be opened.",
        "No controllable fans were discovered.": "No controllable fans were discovered.",
        "No trustworthy CPU/GPU temperature telemetry is available.": "No trustworthy CPU/GPU temperature telemetry is available.",
        "This Apple SMC revision does not expose a supported fan mode key.": "This Apple SMC revision does not expose a supported fan mode key.",
        "Apple thermal control did not yield manual fan mode in time.": "Apple thermal control did not yield manual fan mode in time.",
        "The requested fan response could not be physically confirmed.": "The requested fan response could not be physically confirmed.",
        "The helper could not confirm that macOS regained fan control.": "The helper could not confirm that macOS regained fan control.",
        "The caller is not the user who installed MacFan.": "The caller is not the user who installed MacFan.",
        "The caller executable could not be identified.": "The caller executable could not be identified.",
        "The caller is not a MacFan application executable.": "The caller is not a MacFan application executable.",
        "The caller does not match the app authorized by the installer.": "The caller does not match the app authorized by the installer.",
        "The caller has an invalid code signature.": "The caller has an invalid code signature.",
        "The caller has an unexpected bundle identifier.": "The caller has an unexpected bundle identifier."
    ]

    private static func firstInteger(in text: String, prefix: String, suffix: String) -> Int? {
        guard text.hasPrefix(prefix), text.hasSuffix(suffix) else { return nil }
        let start = text.index(text.startIndex, offsetBy: prefix.count)
        let end = text.index(text.endIndex, offsetBy: -suffix.count)
        guard start <= end else { return nil }
        return Int(text[start..<end])
    }

    private static func captured(_ text: String, prefix: String, suffix: String) -> String? {
        guard text.hasPrefix(prefix), text.hasSuffix(suffix) else { return nil }
        let start = text.index(text.startIndex, offsetBy: prefix.count)
        let end = text.index(text.endIndex, offsetBy: -suffix.count)
        guard start <= end else { return nil }
        let value = String(text[start..<end])
        return value.isEmpty ? nil : value
    }

    private static func firmwareRejection(_ text: String) -> (key: String, code: String)? {
        let prefix = "Apple firmware rejected "
        guard text.hasPrefix(prefix), text.hasSuffix(").") else { return nil }
        let body = text.dropFirst(prefix.count).dropLast(2)
        guard let split = body.range(of: " (0x") else { return nil }
        let key = String(body[..<split.lowerBound])
        let code = String(body[split.upperBound...])
        guard !key.isEmpty, !code.isEmpty else { return nil }
        return (key, code)
    }
}
