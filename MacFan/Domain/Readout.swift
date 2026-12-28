import Foundation

/// Quantities as the interface prints them: the decimal separator and the units
/// follow the language chosen in MacFan, not the language of the process.
enum Readout {
    struct Quantity: Equatable {
        let value: String
        let unit: String
        /// The unit never wraps away from its number.
        var text: String { "\(value)\u{00A0}\(unit)" }
    }

    static func decimal(_ value: Double, digits: Int = 1, locale: Locale = LocalizedCopy.locale) -> String {
        String(format: "%.\(digits)f", locale: locale, value)
    }

    /// A change, with a true minus sign so it lines up with the plus.
    static func signed(_ value: Double, digits: Int = 1, locale: Locale = LocalizedCopy.locale) -> String {
        let magnitude = decimal(abs(value), digits: digits, locale: locale)
        let isZero = !magnitude.contains { ("1"..."9").contains($0) }
        return isZero ? magnitude : (value > 0 ? "+" : "−") + magnitude
    }

    static func watts(_ value: Double, digits: Int = 1, locale: Locale = LocalizedCopy.locale) -> String {
        "\(decimal(value, digits: digits, locale: locale))\u{00A0}W"
    }

    /// "78%" in English, "78 %" in French, where the sign keeps its space.
    static func percent(_ value: Double) -> String {
        percent(text: "\(Int(value.rounded()))")
    }

    static func percent(text: String) -> String {
        LocalizedCopy.format("%@%%", text)
    }

    /// A whole number with the separators of the language: "2,640" or "2 640".
    static func grouped(_ value: Double, step: Double = 1) -> String {
        ((value / step).rounded() * step).formatted(.number.precision(.fractionLength(0)).locale(LocalizedCopy.locale))
    }

    static func rpm(_ value: Double) -> String {
        LocalizedCopy.format("%d RPM", Int(value.rounded()))
    }

    static func rate(kilobytesPerSecond value: Double, locale: Locale = LocalizedCopy.locale) -> Quantity {
        guard value >= 1_024 else {
            return Quantity(value: decimal(max(0, value), digits: 0, locale: locale), unit: LocalizedCopy.text("KB/s"))
        }
        return Quantity(value: decimal(value / 1_024, locale: locale), unit: LocalizedCopy.text("MB/s"))
    }

    static func bytes(_ bytes: UInt64, locale: Locale = LocalizedCopy.locale) -> Quantity {
        let megabytes = Double(bytes) / 1_048_576
        if megabytes < 1_000 {
            return Quantity(value: decimal(megabytes, digits: 0, locale: locale), unit: LocalizedCopy.text("MB"))
        }
        if megabytes < 1_000 * 1_024 {
            return Quantity(value: decimal(megabytes / 1_024, locale: locale), unit: LocalizedCopy.text("GB"))
        }
        return Quantity(value: decimal(megabytes / 1_048_576, digits: 2, locale: locale), unit: LocalizedCopy.text("TB"))
    }

    /// Storage counts in thousands, like the Finder, so both show one number.
    static func storage(_ bytes: UInt64, locale: Locale = LocalizedCopy.locale) -> Quantity {
        let gigabytes = Double(bytes) / 1_000_000_000
        return gigabytes < 1_000
            ? Quantity(value: decimal(gigabytes, digits: 0, locale: locale), unit: LocalizedCopy.text("GB"))
            : Quantity(value: decimal(gigabytes / 1_000, digits: 2, locale: locale), unit: LocalizedCopy.text("TB"))
    }

    /// "45 s", "12 min", "3 h 5 min", "2 d 4 h". Seconds stay visible under an
    /// hour only where they matter, as in the length of a build.
    static func duration(_ seconds: TimeInterval, showsSeconds: Bool = false) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds.rounded())) : 0
        let days = total / 86_400, hours = total / 3_600 % 24, minutes = total / 60 % 60, rest = total % 60
        if days > 0 { return LocalizedCopy.format("%d d %d h", days, hours) }
        if hours > 0 { return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h" }
        if minutes > 0 { return showsSeconds && rest > 0 ? "\(minutes) min \(rest) s" : "\(minutes) min" }
        return "\(rest) s"
    }

    /// The one clock format of the app: "4:30 AM" in English, "04:30" in French.
    static func time(_ date: Date, showsDay: Bool = false, locale: Locale = LocalizedCopy.locale) -> String {
        let clock = Date.FormatStyle.dateTime.hour().minute()
        return date.formatted((showsDay ? clock.month(.abbreviated).day() : clock).locale(locale))
    }
}

extension Readout {
    /// "Today, 14:05", "Yesterday", or "Mon 21 Dec, 14:05".
    static func moment(_ date: Date, now: Date = .now, showsTime: Bool = true, calendar: Calendar = .current) -> String {
        let day: String
        if calendar.isDate(date, inSameDayAs: now) {
            day = LocalizedCopy.text("Today")
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            day = LocalizedCopy.text("Yesterday")
        } else {
            day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(LocalizedCopy.locale))
        }
        return showsTime ? "\(day), \(time(date))" : day
    }
}
