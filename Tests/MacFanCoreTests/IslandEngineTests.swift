import XCTest
@testable import MacFanCore

final class IslandEngineTests: XCTestCase {
    func testRenderIsDeterministicAndSized() {
        let first = IslandEngine.render(.previewCool, frame: 3)
        let second = IslandEngine.render(.previewCool, frame: 3)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.width, IslandEngine.width)
        XCTAssertEqual(first.height, IslandEngine.height)
        XCTAssertEqual(first.pixels.count, IslandEngine.width * IslandEngine.height * 4)
    }

    func testMuteAndHotPalettesDiffer() {
        let mute = IslandEngine.render(.previewMute, frame: 0)
        let hot = IslandEngine.render(.previewHot, frame: 0)
        XCTAssertNotEqual(mute.pixels, hot.pixels)
    }

    func testSmokeFollowsThermalPressureOnly() {
        var hotWithoutPressure = IslandEngine.State.previewHot
        hotWithoutPressure.thermalPressure = false
        let quiet = IslandEngine.render(hotWithoutPressure, frame: 1)
        let smoking = IslandEngine.render(.previewHot, frame: 1)
        XCTAssertNotEqual(quiet.pixels, smoking.pixels)
    }
}
