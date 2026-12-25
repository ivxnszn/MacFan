import XCTest
@testable import MacFanCore

final class IslandEngineTests: XCTestCase {
    private typealias State = IslandEngine.State

    private func changed(_ a: State, _ b: State, motion: IslandEngine.Motion = .init(), in rect: (x: Range<Int>, y: Range<Int>)) -> Bool {
        let left = IslandEngine.render(a, motion: motion), right = IslandEngine.render(b, motion: motion)
        for y in rect.y {
            for x in rect.x {
                let index = (y * left.width + x) * 4
                if left.pixels[index..<(index + 3)] != right.pixels[index..<(index + 3)] { return true }
            }
        }
        return false
    }

    /// The brightest colour of the current ramp: lava, lit windows, sails.
    private func brightPixels(_ state: State, x: Range<Int>, y: Range<Int>) -> Int {
        let bitmap = IslandEngine.render(state)
        let bright = PixelMood.components(state.mood.ramp[4])
        return y.reduce(0) { total, row in
            total + x.filter { column in
                let index = (row * bitmap.width + column) * 4
                return bitmap.pixels[index] == bright.red && bitmap.pixels[index + 1] == bright.green && bitmap.pixels[index + 2] == bright.blue
            }.count
        }
    }

    func testRenderIsDeterministicAndSized() {
        let first = IslandEngine.render(.previewWarm)
        XCTAssertEqual(first, IslandEngine.render(.previewWarm))
        XCTAssertEqual(first.width, IslandEngine.width)
        XCTAssertEqual(first.height, IslandEngine.height)
        XCTAssertEqual(first.pixels.count, IslandEngine.width * IslandEngine.height * 4)
        XCTAssertEqual(IslandEngine.render(.previewWarm, width: 380).width, 380)
    }

    func testKeptBackdropNeverChangesThePicture() {
        var renderer = IslandRenderer()
        for state in [State.previewCool, .previewHot, .previewMute, .previewThrottled, .previewHot] {
            for width in [194, 380] {
                XCTAssertEqual(
                    renderer.render(state, motion: .init(), width: width),
                    IslandEngine.render(state, width: width)
                )
            }
        }
    }

    func testMoodFollowsTheTemperature() {
        XCTAssertEqual(PixelMood.current(cpuCelsius: nil, thermalPressure: true), .silent)
        XCTAssertEqual(PixelMood.current(cpuCelsius: .nan, thermalPressure: false), .silent)
        XCTAssertEqual(PixelMood.current(cpuCelsius: 61, thermalPressure: false), .cool)
        XCTAssertEqual(PixelMood.current(cpuCelsius: 62, thermalPressure: false), .working)
        XCTAssertEqual(PixelMood.current(cpuCelsius: 82, thermalPressure: false), .hot)
        XCTAssertEqual(PixelMood.current(cpuCelsius: 97, thermalPressure: false), .critical)
        XCTAssertEqual(PixelMood.current(cpuCelsius: 85, thermalPressure: true), .critical)
    }

    func testMoodDoesNotFlickerAroundABoundary() {
        XCTAssertEqual(PixelMood.cool.next(cpuCelsius: 62, thermalPressure: false), .working)
        XCTAssertEqual(PixelMood.working.next(cpuCelsius: 60.5, thermalPressure: false), .working)
        XCTAssertEqual(PixelMood.working.next(cpuCelsius: 59.9, thermalPressure: false), .cool)
        XCTAssertEqual(PixelMood.critical.next(cpuCelsius: 81, thermalPressure: false), .hot)
        XCTAssertEqual(PixelMood.critical.next(cpuCelsius: 50, thermalPressure: false), .cool)
        XCTAssertEqual(PixelMood.hot.next(cpuCelsius: nil, thermalPressure: false), .silent)
        XCTAssertEqual(PixelMood.silent.next(cpuCelsius: 61, thermalPressure: false), .cool)
    }

    /// Text sits on the darkest tone; a selected button inverts the pair.
    func testEveryRampKeepsTextReadable() {
        for mood in PixelMood.allCases {
            for tone in [3, 4] {
                XCTAssertGreaterThanOrEqual(contrast(mood.ramp[tone], mood.ramp[0]), 4.5, "\(mood) tone \(tone)")
            }
            XCTAssertGreaterThanOrEqual(contrast(mood.ramp[2], mood.ramp[0]), 3, "\(mood) bars")
        }
    }

    func testWindowTextIsReadableOnEverySurface() {
        for (name, tone) in MacFanTone.text {
            for surface in [MacFanTone.canvas, MacFanTone.surface, MacFanTone.surfaceHigh, MacFanTone.raised] {
                XCTAssertGreaterThanOrEqual(contrast(tone, surface), 4.5, "\(name) on \(String(surface, radix: 16))")
            }
        }
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            let (red, green, blue) = PixelMood.components(hex)
            let channels = [red, green, blue].map { value -> Double in
                let scaled = Double(value) / 255
                return scaled <= 0.04045 ? scaled / 12.92 : pow((scaled + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }
        let pair = [luminance(a), luminance(b)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }

    func testIconsFillTheirGrid() {
        for icon in PixelIcon.allCases {
            XCTAssertEqual(icon.rows.count, 9, icon.rawValue)
            XCTAssertTrue(icon.rows.allSatisfy { $0.count == 9 && $0.allSatisfy { "#.".contains($0) } }, icon.rawValue)
        }
    }

    /// The flanks below the crater. No heat, no lava — and no reading, no lava.
    func testLavaNeedsMeasuredHeat() {
        let flank = (x: 80..<114, y: 46..<70)
        XCTAssertEqual(brightPixels(.previewCool, x: flank.x, y: flank.y), 0)
        XCTAssertEqual(brightPixels(.previewMute, x: flank.x, y: flank.y), 0)
        XCTAssertGreaterThan(brightPixels(.previewHot, x: flank.x, y: flank.y), 20)
    }

    func testSmokeFollowsThermalPressureOnly() {
        var hot = State.previewThrottled
        hot.thermalPressure = false
        XCTAssertEqual(hot.mood, State.previewThrottled.mood)
        XCTAssertTrue(changed(hot, .previewThrottled, in: (80..<130, 0..<40)))
        var milder = hot
        milder.fanRPM = 1_000
        milder.listeningPortCount = 0
        XCTAssertFalse(changed(hot, milder, in: (80..<130, 0..<40)))
    }

    func testOneWindowLightsForEachListeningPort() {
        var state = State.previewCool
        var last = -1
        for ports in 0...IslandEngine.windowCount {
            state.listeningPortCount = ports
            let lit = brightPixels(state, x: 46..<90, y: 78..<82)
            XCTAssertGreaterThan(lit, last, "Port \(ports) must light a window")
            last = lit
        }
        state.listeningPortCount = 40
        XCTAssertEqual(state.litWindows, IslandEngine.windowCount)
    }

    func testMillTurnsOnlyWithTheFans() {
        var motion = IslandEngine.Motion()
        motion.advance(.previewCool)
        XCTAssertEqual(motion.millAngle, IslandEngine.Motion().millAngle, "Stopped fans leave the mill still")
        motion.advance(.previewHot)
        XCTAssertGreaterThan(motion.millAngle, IslandEngine.Motion().millAngle)
        XCTAssertEqual(State.previewMute.millStep, 0)
    }

    func testMacWithoutFansHasNoMill() {
        var fanless = State.previewCool
        fanless.hasFan = false
        XCTAssertTrue(changed(fanless, .previewCool, in: (138..<170, 46..<88)))
    }

    func testTideFollowsMemory() {
        var full = State.previewCool
        full.memoryPressure = 1
        XCTAssertTrue(changed(.previewCool, full, in: (0..<194, 80..<92)))
        full.memoryPressure = 7
        XCTAssertEqual(IslandEngine.render(full).height, IslandEngine.height)
    }

    /// Greeting the salamander or an easter egg must never alter a reading.
    func testDecorationLeavesTheReadingsAlone() {
        var motion = IslandEngine.Motion()
        motion.celebrating = true
        motion.sinceGreeting = 6
        let plain = IslandEngine.render(.previewHot), party = IslandEngine.render(.previewHot, motion: motion)
        for y in 46..<90 {
            for x in 52..<130 {
                let index = (y * plain.width + x) * 4
                XCTAssertEqual(plain.pixels[index], party.pixels[index], "\(x),\(y)")
            }
        }
        XCTAssertNotEqual(plain, party)
    }

    func testGreetingEndsByItself() {
        var motion = IslandEngine.Motion()
        motion.sinceGreeting = 0
        for _ in 0..<30 { motion.advance(.previewCool) }
        XCTAssertNil(motion.sinceGreeting)
    }

    func testSpritesAreRectangular() {
        for sprite in [IslandSprites.salamander, IslandSprites.palm] + IslandSprites.fan {
            XCTAssertEqual(Set(sprite.map(\.count)).count, 1)
        }
        XCTAssertTrue(IslandSprites.fan.allSatisfy { $0.count == 9 && $0[0].count == 9 })
    }
}
