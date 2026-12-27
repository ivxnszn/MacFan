import Foundation

/// The colours of the dashboard and the settings. Charts need a ground that
/// stays put, so these follow the style and not the temperature.
struct WindowTones: Equatable, Sendable {
    let canvas: UInt32
    let surface: UInt32
    let surfaceHigh: UInt32
    let raised: UInt32
    let stroke: UInt32

    let primary: UInt32
    let secondary: UInt32
    let muted: UInt32

    let blue: UInt32
    let sky: UInt32
    let cyan: UInt32
    let mint: UInt32
    let indigo: UInt32
    let violet: UInt32
    let rose: UInt32
    let purple: UInt32
    let amber: UInt32
    let amberLight: UInt32
    let coral: UInt32

    static var current: WindowTones { of(.current) }

    static func of(_ style: AppStyle) -> WindowTones {
        switch style {
        case .horizon: horizon
        case .paper: paper
        case .pocket: pocket
        case .lines: lines
        }
    }

    private static let horizon = WindowTones(
        canvas: 0x0b1c26, surface: 0x0e2430, surfaceHigh: 0x122d3b, raised: 0x1b404f, stroke: 0x2a5768,
        primary: 0xfff3dc, secondary: 0xcdcdbd, muted: 0x9fb1b0,
        blue: 0x86bfee, sky: 0x6cc7dd, cyan: 0x74cfc4, mint: 0xa6d3ae, indigo: 0xb1b3f7, violet: 0xcba4ec,
        rose: 0xeba9b4, purple: 0xe09fe4, amber: 0xffb445, amberLight: 0xffcf8c, coral: 0xff9a6e
    )

    private static let paper = WindowTones(
        canvas: 0xfafbfd, surface: 0xf4f5f9, surfaceHigh: 0xffffff, raised: 0xe9ebf2, stroke: 0xcfd3de,
        primary: 0x12141d, secondary: 0x4a5061, muted: 0x5a6072,
        blue: 0x2e69b2, sky: 0x0b7290, cyan: 0x0a7575, mint: 0x047755, indigo: 0x655cb8, violet: 0x8252b2,
        rose: 0xa7486a, purple: 0x97499c, amber: 0x925d0b, amberLight: 0x846305, coral: 0xbb3f00
    )

    private static let pocket = WindowTones(
        canvas: 0xdcd8f3, surface: 0xd3ceee, surfaceHigh: 0xf1effc, raised: 0xc6c0e8, stroke: 0x938cc4,
        primary: 0x1c1b2b, secondary: 0x3a3560, muted: 0x4a4574,
        blue: 0x115096, sky: 0x01576f, cyan: 0x085a5a, mint: 0x095b41, indigo: 0x4f439d, violet: 0x693996,
        rose: 0x8b2f52, purple: 0x7c2f82, amber: 0x734701, amberLight: 0x684c00, coral: 0x902f00
    )

    private static let lines = WindowTones(
        canvas: 0x1d1424, surface: 0x241a2c, surfaceHigh: 0x2a1d33, raised: 0x3a2947, stroke: 0x503d5e,
        primary: 0xf6effa, secondary: 0xc6b7cf, muted: 0xab9ab6,
        blue: 0x7fb2f5, sky: 0x8fd8e8, cyan: 0x6fd0c8, mint: 0x6fd0a0, indigo: 0xa9a3fb, violet: 0xc69af5,
        rose: 0xf394b4, purple: 0xe094e4, amber: 0xf0a63c, amberLight: 0xf2d35e, coral: 0xff9466
    )

    /// The small buttons of the windows speak the vocabulary of the popover.
    var palette: StylePalette {
        StylePalette(
            ground: canvas, ink: primary, label: secondary, accent: amber,
            track: stroke, raised: raised, action: primary, onAction: canvas
        )
    }

    /// Tones used for text, which must stay readable on every surface.
    var text: [String: UInt32] {
        [
            "primary": primary, "secondary": secondary, "muted": muted, "blue": blue, "sky": sky, "cyan": cyan,
            "mint": mint, "indigo": indigo, "violet": violet, "rose": rose, "purple": purple,
            "amber": amber, "amberLight": amberLight, "coral": coral
        ]
    }

    var surfaces: [UInt32] { [canvas, surface, surfaceHigh, raised] }
}
