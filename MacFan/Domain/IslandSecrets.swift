import Foundation

/// Hidden island moments. They never replace a temperature, never fire from
/// an alert, and never keep the animation running in Low Power Mode.
enum IslandSecrets {
    static let keyboardCode = "volcano"

    static func isElevenEleven(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour == 11 && parts.minute == 11
    }

    static func matchesKeyboardCode(_ buffer: String) -> Bool {
        buffer.lowercased().hasSuffix(keyboardCode)
    }

    /// Clears the buffer after a match so one typed code records one encounter.
    static func consumeKeyboardCode(_ buffer: inout String) -> Bool {
        guard matchesKeyboardCode(buffer) else { return false }
        buffer = ""
        return true
    }
}
