import XCTest
@testable import MacFanCore

final class ManualHeatTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func follow(_ readings: [Double], every step: TimeInterval = 3) -> [Double] {
        var curve = CurveTemperature()
        return readings.enumerated().map { index, reading in
            curve.read(reading, at: start.addingTimeInterval(Double(index) * step))
            return curve.celsius ?? .nan
        }
    }

    /// Readings of a MacBook Pro at rest, one every three seconds.
    func testTheJumpsOfOneCoreDoNotMoveTheCurve() {
        let followed = follow([53, 52, 73, 53, 54, 72, 73, 53, 52, 55, 71, 53, 52, 54])
        let jumps = zip(followed, followed.dropFirst()).map { abs($1 - $0) }
        XCTAssertLessThan(jumps.max() ?? 99, 5, "\(followed)")
        XCTAssertLessThan(followed.max() ?? 99, 62, "\(followed)")
    }

    func testALastingRiseIsFollowedWithinHalfAMinute() {
        XCTAssertEqual(follow([55] + Array(repeating: 78, count: 11)).last ?? 0, 78, accuracy: 3)
    }

    func testRealHeatIsFollowedAtOnce() {
        XCTAssertEqual(follow([54, 84]).last, 84)
        XCTAssertEqual(follow([54, CurveTemperature.hot]).last, CurveTemperature.hot)
    }

    func testAFallTakesLongerThanARise() {
        let rise = follow([55, 75]).last! - 55, fall = 75 - follow([75, 55]).last!
        XCTAssertGreaterThan(rise, fall)
        XCTAssertGreaterThan(fall, 0)
    }

    func testNothingIsKeptAcrossASilenceOrALostSensor() {
        XCTAssertEqual(follow([75, 50], every: 90).last, 50)
        var curve = CurveTemperature()
        curve.read(75, at: start)
        curve.read(nil, at: start.addingTimeInterval(3))
        XCTAssertNil(curve.celsius)
        curve.read(50, at: start.addingTimeInterval(6))
        XCTAssertEqual(curve.celsius, 50)
        curve.read(.nan, at: start.addingTimeInterval(9))
        XCTAssertNil(curve.celsius)
    }

    func testManualIsRaisedBeforeTheHelperHasToAndComesBackOnceItHasCooled() {
        XCTAssertLessThan(ManualHeatGuard.limit, CriticalHeat.celsius)
        var heat = ManualHeatGuard()
        func read(_ celsius: Double?, _ seconds: Double) -> Bool {
            heat.read(celsius, at: start.addingTimeInterval(seconds))
            return heat.isRaised
        }
        XCTAssertFalse(read(89, 0))
        XCTAssertTrue(read(90, 3))
        XCTAssertTrue(read(70, 6), "one cool reading is not enough")
        XCTAssertTrue(read(85, 12))
        XCTAssertTrue(read(70, 15), "the wait starts again")
        XCTAssertTrue(read(nil, 20), "a lost sensor changes nothing")
        XCTAssertTrue(read(70, 27))
        XCTAssertFalse(read(70, 30))
    }

    func testNoFanStaysBelowItsMaximumAtACriticalTemperature() {
        let asked = [0: 3_400.0, 1: 3_400], most = [0: 6_800.0, 1: 7_000]
        XCTAssertEqual(CriticalHeat.targets(asked, maximums: most, at: 91.9), asked)
        XCTAssertEqual(CriticalHeat.targets(asked, maximums: most, at: 92), most)
    }
}
