import XCTest
@testable import MacFanCore

final class PixelSceneTests: XCTestCase {
    private let width = 140, height = 84

    private func horizon(_ celsius: Double?, wind: Double = 0, isBusy: Bool = false, settled: Bool = true) -> HorizonScene {
        let mood = PixelMood.current(cpuCelsius: celsius, thermalPressure: false)
        var scene = HorizonScene(.init(
            mood: mood, celsius: celsius, ridge: [Double?](repeating: celsius, count: 60),
            farRidge: [Double?](repeating: wind, count: 60), wind: wind, isBusy: isBusy
        ))
        if settled { scene.settle() }
        return scene
    }

    /// First row of the sun in the column of its centre.
    private func sunRow(_ scene: HorizonScene) -> Int? {
        var scene = scene
        let picture = scene.draw(width: width, height: height)
        let sun = PixelBitmap.word(HorizonPalette.of(scene.state.mood).sun)
        return (0..<height).first { picture[width - HorizonScene.sunInset, $0] == sun }
    }

    /// First row of the ground at the right edge.
    private func ridgeRow(_ scene: HorizonScene) -> Int? {
        var scene = scene
        let picture = scene.draw(width: width, height: height)
        let ground = PixelBitmap.word(HorizonPalette.of(scene.state.mood).ground)
        return (0..<height).first { picture[width - 1, $0] == ground && ($0 == height - 1 || picture[width - 1, $0 + 1] == ground) }
    }

    func testBitmapKeepsColoursAndIgnoresWhatFallsOutside() {
        var picture = PixelBitmap(width: 3, height: 2, fill: 0x112233)
        XCTAssertEqual(picture[0, 0], 0xff332211, "red is the first byte in memory")
        picture.put(3, 0, word: 0)
        picture.put(0, -1, word: 0)
        XCTAssertEqual(picture, PixelBitmap(width: 3, height: 2, fill: 0x112233))
        picture.sprite(["#."], x: 1, y: 1, inks: ["#": 0xffffff])
        XCTAssertEqual(picture[1, 1], 0xffffffff)
        XCTAssertEqual(picture[2, 1], 0xff332211)
    }

    func testTheSunAndTheRidgeRiseWithTheTemperature() throws {
        let cool = try XCTUnwrap(sunRow(horizon(44))), hot = try XCTUnwrap(sunRow(horizon(91)))
        XCTAssertLessThan(hot, cool)
        let low = try XCTUnwrap(ridgeRow(horizon(44))), high = try XCTUnwrap(ridgeRow(horizon(91)))
        XCTAssertLessThan(high, low)
    }

    func testNeitherTheRidgeNorTheSalamanderReachesTheFigures() {
        var scene = horizon(105, wind: 1)
        var state = scene.state
        state.textRows = 48
        state.wind = 0
        scene.show(state)
        for (width, height) in [(140, 88), (330, 80)] {
            let picture = scene.draw(width: width, height: height)
            let land = [HorizonPalette.of(state.mood).ground, HorizonPalette.of(state.mood).far].map(PixelBitmap.word)
            for y in 0..<48 {
                for x in 0..<82 where land.contains(picture[x, y]) { return XCTFail("land behind the figures at \(x), \(y)") }
            }
        }
    }

    func testASilentSensorHasNoSun() {
        XCTAssertNil(sunRow(horizon(nil)))
    }

    func testTheSunTravelsAndThenRests() throws {
        var scene = horizon(76, settled: false)
        let start = try XCTUnwrap(sunRow(scene))
        XCTAssertTrue(scene.isMoving)
        var ticks = 0
        while scene.isMoving, ticks < 100 { scene.advance(); ticks += 1 }
        XCTAssertLessThan(ticks, 40, "the picture must come to rest")
        XCTAssertLessThan(try XCTUnwrap(sunRow(scene)), start)
        XCTAssertEqual(sunRow(scene), sunRow(horizon(76)))
    }

    func testAQuietMacStopsTheClock() {
        XCTAssertFalse(horizon(44).isMoving, "no wind, no work, nothing to redraw")
        XCTAssertTrue(horizon(44, wind: 0.4).isMoving)
        XCTAssertTrue(horizon(44, isBusy: true).isMoving)
        XCTAssertFalse(FanScene(.init(speed: 0)).isMoving)
        XCTAssertTrue(FanScene(.init(speed: 0.2)).isMoving)
    }

    func testKeptLandNeverChangesThePicture() {
        var reused = horizon(44)
        for celsius in [44.0, 91, 103, 63, 91] {
            var state = horizon(celsius).state
            state.ridge[10] = celsius - 9
            reused.show(state)
            reused.settle()
            for size in [(140, 84), (330, 64)] {
                var fresh = HorizonScene(state)
                fresh.settle()
                XCTAssertEqual(reused.draw(width: size.0, height: size.1), fresh.draw(width: size.0, height: size.1))
            }
        }
    }

    func testAMoodChangeDissolvesFromTheOldSky() {
        var scene = horizon(76)
        let before = scene.draw(width: width, height: height)
        var next = scene.state
        next.mood = .hot
        scene.show(next)
        let during = scene.draw(width: width, height: height)
        var after = scene
        after.settle()
        let end = after.draw(width: width, height: height)
        XCTAssertNotEqual(during, before)
        XCTAssertNotEqual(during, end)
    }

    func testNoWindCrossesTheFigures() {
        var windy = horizon(103, wind: 1), calm = horizon(103, wind: 1)
        var state = calm.state
        state.wind = 0
        calm.show(state)
        for _ in 0..<40 {
            windy.advance()
            let picture = windy.draw(width: width, height: height), still = calm.draw(width: width, height: height)
            for y in 0..<(height / 2) {
                for x in 0..<82 where picture[x, y] != still[x, y] { return XCTFail("wind over the figures at \(x), \(y)") }
            }
        }
    }

    func testTheSalamanderCanBeFoundAndHops() throws {
        var scene = horizon(76)
        XCTAssertNil(scene.salamanderFrame, "nothing is drawn yet")
        let before = scene.draw(width: width, height: height)
        let home = try XCTUnwrap(scene.salamanderFrame)
        XCTAssertTrue((0..<width).contains(home.x.lowerBound))
        XCTAssertFalse(scene.touch(x: 2, y: 2))
        XCTAssertFalse(scene.isMoving)
        XCTAssertTrue(scene.touch(x: home.x.lowerBound + 8, y: home.y.lowerBound + 8))
        XCTAssertTrue(scene.isMoving)
        for _ in 0..<3 { scene.advance() }
        XCTAssertNotEqual(scene.draw(width: width, height: height), before)
        for _ in 0..<10 { scene.advance() }
        XCTAssertFalse(scene.isMoving)
    }

    func testTheFanTurnsForwardAtEverySpeed() {
        for speed in [0.05, 0.5, 1.0] {
            var fan = FanScene(.init(speed: speed))
            let before = fan.draw(width: FanScene.side, height: FanScene.side)
            fan.advance()
            XCTAssertNotEqual(fan.draw(width: FanScene.side, height: FanScene.side), before)
        }
        var stopped = FanScene(.init(speed: 0))
        let before = stopped.draw(width: 36, height: 36)
        stopped.advance()
        XCTAssertEqual(stopped.draw(width: 36, height: 36), before)
    }

    func testSpritesAreRectangles() {
        for rows in [PixelSprites.salamander, PixelSprites.salamanderStride] + PixelSprites.fan {
            XCTAssertEqual(Set(rows.map(\.count)).count, 1)
        }
        XCTAssertEqual(PixelSprites.salamander.count, PixelSprites.salamanderStride.count)
    }

    func testDotDigitsAreCompleteAndSetToTheRight() {
        for character in "0123456789—" {
            let rows = DotDigits.pattern(character)
            XCTAssertEqual(rows?.count, DotDigits.rows, "\(character)")
            XCTAssertTrue(rows?.allSatisfy { $0.count == DotDigits.columns } ?? false, "\(character)")
        }
        XCTAssertEqual(DotDigits.places("91°", count: 3), [nil, DotDigits.pattern("9"), DotDigits.pattern("1")])
        XCTAssertEqual(DotDigits.places("1234", count: 3).count, 3)
        XCTAssertEqual(DotDigits.places("", count: 3), [nil, nil, nil])
    }
}
