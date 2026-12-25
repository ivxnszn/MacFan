import Foundation

/// The window palette. Every accent belongs to an island ramp.
enum MacFanTone {
    static let canvas: UInt32 = 0x0b1020
    static let surface: UInt32 = 0x0f1629
    static let surfaceHigh: UInt32 = 0x131c34
    static let raised: UInt32 = 0x1c2947
    static let stroke: UInt32 = 0x24345a

    static let primary: UInt32 = 0xf3f7dc
    static let secondary: UInt32 = 0xb4c3d6
    static let muted: UInt32 = 0x8b9cb8

    static let blue: UInt32 = 0x5a9cc6
    static let sky: UInt32 = 0x79bfd0
    static let cyan: UInt32 = 0x8fd0cf
    static let mint: UInt32 = 0x9fdcb9
    static let indigo: UInt32 = 0x9a8fd0
    static let violet: UInt32 = 0xb583c9
    static let rose: UInt32 = 0xdfa3b4
    static let purple: UInt32 = 0xb884c4
    static let amber: UInt32 = 0xf5b04a
    static let amberLight: UInt32 = 0xf9c877
    static let coral: UInt32 = 0xff8f5c

    /// Tones used for text, which must stay readable on every surface.
    static let text: [String: UInt32] = [
        "primary": primary, "secondary": secondary, "muted": muted, "blue": blue, "sky": sky, "cyan": cyan,
        "mint": mint, "indigo": indigo, "violet": violet, "rose": rose, "purple": purple,
        "amber": amber, "amberLight": amberLight, "coral": coral
    ]
}
