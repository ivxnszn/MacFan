import Foundation

/// Quantities as the interface prints them: the decimal separator and the units
/// follow the language chosen in MacFan, not the language of the process.
enum Readout {
    struct Quantity: Equatable {
        let value: String
        let unit: String
        var text: String { "\(value) \(unit)" }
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
        "\(decimal(value, digits: digits, locale: locale)) W"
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
}

/// The top of a chart axis for a rate that has no natural maximum.
enum ChartScale {
    /// The next 1, 2 or 5 above the peak, counted in the unit the label uses, so
    /// the axis reads "2 MB/s" and not "1.9 MB/s".
    static func rateCeiling(peakKilobytesPerSecond peak: Double) -> Double {
        guard peak.isFinite, peak > 10 else { return 10 }
        let unit: Double = peak > 500 ? 1_024 : 1
        let magnitude = pow(10, floor(log10(peak / unit)))
        for step in [1.0, 2, 5, 10] where step * magnitude * unit >= peak { return step * magnitude * unit }
        return 10 * magnitude * unit
    }
}
