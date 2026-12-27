import XCTest
@testable import MacFanCore

final class StyleTests: XCTestCase {
    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            let (red, green, blue) = PixelMood.components(hex)
            let linear = [red, green, blue].map { value -> Double in
                let share = Double(value) / 255
                return share <= 0.04045 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        let first = luminance(a), second = luminance(b)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    func testEveryPopoverColourIsReadableInEveryStyleAndMood() {
        for style in AppStyle.allCases {
            for mood in PixelMood.allCases {
                let palette = style.palette(mood), name = "\(style) \(mood)"
                XCTAssertGreaterThanOrEqual(contrast(palette.ink, palette.ground), 6.5, "\(name): values")
                XCTAssertGreaterThanOrEqual(contrast(palette.label, palette.ground), 4.5, "\(name): labels")
                XCTAssertGreaterThanOrEqual(contrast(palette.ink, palette.raised), 4.5, "\(name): selected mode")
                XCTAssertGreaterThanOrEqual(contrast(palette.onAction, palette.action), 4.5, "\(name): button")
                XCTAssertGreaterThanOrEqual(contrast(palette.accent, palette.ground), 3, "\(name): gauges")
            }
        }
        let shell = StylePalette.pocketCase
        XCTAssertGreaterThanOrEqual(contrast(shell.ink, shell.ground), 6.5)
        XCTAssertGreaterThanOrEqual(contrast(shell.label, shell.ground), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(shell.onAction, shell.action), 4.5)
    }

    func testEveryWindowToneIsReadableOnEverySurface() {
        for style in AppStyle.allCases {
            let tones = WindowTones.of(style)
            for (name, tone) in tones.text {
                for surface in tones.surfaces {
                    XCTAssertGreaterThanOrEqual(contrast(tone, surface), 4.5, "\(style) \(name) on \(String(surface, radix: 16))")
                }
            }
        }
    }

    /// A pill writes in a tone over a veil of the same tone.
    func testEveryAccentIsReadableOnItsOwnTint() {
        for style in AppStyle.allCases {
            let tones = WindowTones.of(style)
            for (name, tone) in tones.text {
                for surface in [tones.surface, tones.surfaceHigh] {
                    let veil = StylePalette.mix(tone, into: surface, 0.12)
                    XCTAssertGreaterThanOrEqual(contrast(tone, veil), 4.5, "\(style) \(name)")
                }
            }
        }
    }

    func testMoodsOfOneStyleNeverShareAnAccent() {
        for style in AppStyle.allCases {
            let marks = PixelMood.allCases.map { style == .pocket ? style.palette($0).ground : style.palette($0).accent }
            XCTAssertEqual(Set(marks).count, marks.count, "\(style)")
        }
    }

    func testLightStylesHaveALightGround() {
        for style in AppStyle.allCases {
            let canvas = WindowTones.of(style).canvas
            XCTAssertEqual(contrast(canvas, 0x000000) > contrast(canvas, 0xffffff), style.isLight, "\(style)")
        }
    }
}
