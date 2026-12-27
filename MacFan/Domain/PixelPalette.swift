import Foundation

/// The band of the current temperature. It picks the colours of every surface,
/// so the colour of the popover is itself a reading.
enum PixelMood: String, CaseIterable, Sendable {
    /// No trustworthy temperature. Nothing is estimated, so nothing is coloured.
    case silent
    case cool
    case working
    case hot
    case critical

    static func current(cpuCelsius: Double?, thermalPressure: Bool) -> PixelMood {
        guard let cpuCelsius, cpuCelsius.isFinite else { return .silent }
        if thermalPressure || cpuCelsius >= 97 { return .critical }
        if cpuCelsius >= 82 { return .hot }
        if cpuCelsius >= 62 { return .working }
        return .cool
    }

    /// The same bands with two degrees of slack on the way down, so a Mac that
    /// hovers around a boundary does not repaint every few seconds.
    func next(cpuCelsius: Double?, thermalPressure: Bool) -> PixelMood {
        let target = Self.current(cpuCelsius: cpuCelsius, thermalPressure: thermalPressure)
        guard let cpuCelsius, target != .silent, self != .silent, target.rank < rank else { return target }
        let held = Self.current(cpuCelsius: cpuCelsius + 2, thermalPressure: thermalPressure)
        return held.rank < rank ? held : self
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    static func components(_ hex: UInt32) -> (red: UInt8, green: UInt8, blue: UInt8) {
        (UInt8((hex >> 16) & 0xff), UInt8((hex >> 8) & 0xff), UInt8(hex & 0xff))
    }
}

/// Ordered dithering: the same 8×8 matrix for the sky and every bar.
enum PixelDither {
    static let size = 8

    static let thresholds: [Float] = (0..<64).map { index in
        let x = index % 8, y = index / 8
        var value = 0
        for bit in 0..<3 {
            let xBit = (x >> bit) & 1, yBit = (y >> bit) & 1
            value |= (((xBit ^ yBit) << 1) | yBit) << (4 - 2 * bit)
        }
        return (Float(value) + 0.5) / 64
    }
}
