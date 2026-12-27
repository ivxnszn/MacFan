import Foundation

/// The four faces of MacFan. They show the same readings and run the same
/// commands; the layout, the type, the colours and the motion are their own.
enum AppStyle: String, CaseIterable, Identifiable, Sendable {
    /// A landscape. The sun climbs with the temperature.
    case horizon
    /// Black figures on white, and one colour that means heat.
    case paper
    /// A handheld machine: a liquid-crystal screen, a fan and four keys.
    case pocket
    /// One line for each value, with its last ten minutes.
    case lines

    static let defaultsKey = "macfan.style"
    static let fixtureSuite = "local.macfan.ui-fixture"
    private static let isFixture = ProcessInfo.processInfo.environment["MACFAN_UI_TEST_MODE"] == "1"

    var id: String { rawValue }

    /// The style chosen in Settings. Colours and fonts are looked up here, so
    /// every surface follows one preference.
    static var current: AppStyle {
        let defaults = isFixture ? UserDefaults(suiteName: fixtureSuite) : .standard
        return defaults?.string(forKey: defaultsKey).flatMap(AppStyle.init) ?? .horizon
    }

    var title: String {
        switch self {
        case .horizon: LocalizedCopy.text("Horizon")
        case .paper: LocalizedCopy.text("Paper")
        case .pocket: LocalizedCopy.text("Pocket")
        case .lines: LocalizedCopy.text("Lines")
        }
    }

    var summary: String {
        switch self {
        case .horizon: LocalizedCopy.text("The sun climbs with the heat")
        case .paper: LocalizedCopy.text("Big figures, one colour")
        case .pocket: LocalizedCopy.text("A screen, a fan, four keys")
        case .lines: LocalizedCopy.text("Every value and its curve")
        }
    }

    var isLight: Bool { self == .paper || self == .pocket }

    /// The colours of the popover for one temperature band.
    func palette(_ mood: PixelMood) -> StylePalette {
        switch self {
        case .horizon:
            let sky = HorizonPalette.of(mood)
            return StylePalette(
                ground: sky.ground, ink: HorizonPalette.cream, label: StylePalette.mix(HorizonPalette.cream, into: sky.ground, 0.78),
                accent: sky.sky[3], track: StylePalette.mix(HorizonPalette.cream, into: sky.ground, 0.24),
                raised: StylePalette.mix(HorizonPalette.cream, into: sky.ground, 0.14),
                action: HorizonPalette.cream, onAction: sky.ground
            )
        case .paper:
            let accent: UInt32 = switch mood {
            case .silent: 0x5a6072
            case .cool: 0x0e9f83
            case .working: 0x5b45f0
            case .hot: 0xff5a1f
            case .critical: 0xd6003c
            }
            return StylePalette(
                ground: 0xfafbfd, ink: 0x12141d, label: 0x5a6072, accent: accent,
                track: 0xe3e6ee, raised: 0xeceef4, action: 0x12141d, onAction: 0xffffff
            )
        case .pocket:
            let screen: UInt32 = switch mood {
            case .silent: 0xc7ccd1
            case .cool: 0xb9e3cf
            case .working: 0xe3e784
            case .hot: 0xffb774
            case .critical: 0xff8178
            }
            let ink: UInt32 = 0x1b2230
            return StylePalette(
                ground: screen, ink: ink, label: ink, accent: ink, track: StylePalette.mix(ink, into: screen, 0.18),
                raised: StylePalette.mix(ink, into: screen, 0.1), action: ink, onAction: screen
            )
        case .lines:
            let accent: UInt32 = switch mood {
            case .silent: 0xb7aebd
            case .cool: 0x8fd8e8
            case .working: 0xf2d35e
            case .hot: 0xff9466
            case .critical: 0xff5c8a
            }
            return StylePalette(
                ground: 0x1d1424, ink: 0xf6effa, label: 0xc6b7cf, accent: accent,
                track: 0x3b2c45, raised: 0x463450,
                // Grey would look switched off.
                action: mood == .silent ? 0xf6effa : accent, onAction: 0x170f1d
            )
        }
    }
}

/// What the popover paints with. A colour never carries a second meaning: the
/// accent follows the temperature, everything else is neutral.
struct StylePalette: Equatable, Sendable {
    var ground: UInt32
    /// Values and titles.
    var ink: UInt32
    /// Names, units and remarks.
    var label: UInt32
    /// Marks that follow the temperature.
    var accent: UInt32
    /// Rules, and the empty part of a gauge.
    var track: UInt32
    /// The selected mode, and what the pointer is over.
    var raised: UInt32
    /// The one large button, and its text.
    var action: UInt32
    var onAction: UInt32

    /// The case of the pocket machine, around its screen.
    static let pocketCase = StylePalette(
        ground: 0xbdb7e6, ink: 0x1c1b2b, label: 0x3a3560, accent: 0xff6a3d,
        track: 0x938cc4, raised: 0xdad6f5, action: 0xff6a3d, onAction: 0x2a0b02
    )

    static func mix(_ top: UInt32, into bottom: UInt32, _ share: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { result, shift in
            let over = Double((top >> shift) & 0xff), under = Double((bottom >> shift) & 0xff)
            return result | UInt32((under + (over - under) * share).rounded()) << shift
        }
    }
}

/// The landscape of the Horizon style, from the top of the sky to its foot.
struct HorizonPalette: Equatable, Sendable {
    let sky: [UInt32]
    let far: UInt32
    let ground: UInt32
    let sun: UInt32

    static let cream: UInt32 = 0xfff3dc

    static func of(_ mood: PixelMood) -> HorizonPalette {
        switch mood {
        case .silent:
            HorizonPalette(sky: [0x24262c, 0x343740, 0x4a4e59, 0x8d939f, 0xa9aeb8], far: 0x3b3e47, ground: 0x17181c, sun: 0xeceef0)
        case .cool:
            HorizonPalette(sky: [0x0f3a4a, 0x1d6169, 0x4e9e93, 0xa6d3ae, 0xf1ebbe], far: 0x2f7a78, ground: 0x0b2430, sun: 0xfff8dc)
        case .working:
            HorizonPalette(sky: [0x2c2560, 0x5a4596, 0xa071bb, 0xeba9b4, 0xffe0ae], far: 0x6a4f9e, ground: 0x1b1638, sun: 0xfff4d6)
        case .hot:
            HorizonPalette(sky: [0x3a0f45, 0x7c1c5c, 0xce3d5c, 0xff8558, 0xffcf8c], far: 0x8e2a5e, ground: 0x250a31, sun: 0xfff1c6)
        case .critical:
            HorizonPalette(sky: [0x2a0610, 0x6c0a20, 0xbf132c, 0xfb4a2c, 0xffb445], far: 0x7e1024, ground: 0x1c050b, sun: 0xffffff)
        }
    }
}
