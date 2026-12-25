import Foundation

/// The five-tone ramps behind every surface. One ramp is active at a time, so
/// the colour of the window is itself a reading: it changes with the Mac.
enum PixelMood: String, CaseIterable, Sendable {
    /// No trustworthy temperature. Nothing is estimated, so nothing is coloured.
    case silent
    case cool
    case working
    case hot
    case critical

    /// Tones from darkest to lightest.
    var ramp: [UInt32] {
        switch self {
        case .silent: [0x15161a, 0x343740, 0x666b76, 0xa6abb4, 0xeceef0]
        case .cool: [0x0d1730, 0x1f3f6e, 0x3f7fa8, 0x8fd0cf, 0xf3f7dc]
        case .working: [0x1b1434, 0x46306f, 0x8a55a0, 0xdfa3b4, 0xffeed6]
        case .hot: [0x2a1410, 0x7a2f1a, 0xc9601f, 0xf5b04a, 0xfff0bf]
        case .critical: [0x2a0a14, 0x7d1226, 0xcf2f2b, 0xff8f5c, 0xffe6b0]
        }
    }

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

/// Ordered dithering: the same 8×8 matrix for the island and every bar.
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

    /// The ramp index for a tone between 0 and 1 at one pixel.
    @inline(__always)
    static func level(_ tone: Float, x: Int, y: Int) -> Int {
        let scaled = min(0.9999, max(0, tone)) * 4
        let base = Int(scaled)
        return min(4, base + (scaled - Float(base) > thresholds[(y & 7) * 8 + (x & 7)] ? 1 : 0))
    }
}
