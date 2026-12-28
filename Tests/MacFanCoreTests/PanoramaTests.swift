import XCTest
@testable import MacFanCore

final class PanoramaTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testColumnsAndDatesPointAtEachOther() {
        let trail = PanoramaTrail(start: start, end: start.addingTimeInterval(5_400), celsius: [Double?](repeating: 60, count: 450), fans: [], isLive: true)
        for column in [0, 7, 224, 449] { XCTAssertEqual(trail.column(at: trail.date(at: column)), column) }
        XCTAssertNil(trail.column(at: start.addingTimeInterval(-1)))
        XCTAssertNil(PanoramaTrail.empty.column(at: start))
    }

    func testThePointerSkipsWhatWasNotRecorded() {
        let trail = PanoramaTrail(start: start, end: start.addingTimeInterval(90), celsius: [50, nil, nil, nil, nil, nil, nil, 70, 71], fans: [], isLive: false)
        XCTAssertEqual(trail.recorded(near: 1), 0)
        XCTAssertEqual(trail.recorded(near: 5), 7)
        XCTAssertNil(PanoramaTrail(start: start, end: start.addingTimeInterval(9), celsius: [nil, nil], fans: [], isLive: false).recorded(near: 0))
        XCTAssertEqual(trail.step(from: 7, by: -1), 0)
        XCTAssertNil(trail.step(from: 8, by: 1))
        XCTAssertEqual(trail.peak?.column, 8)
    }

    func testASeriesNeverLosesItsPeakOrItsHoles() {
        var series = [Double?](repeating: 50, count: 100)
        series[43] = 97
        XCTAssertEqual(TrailSeries.fit(series, to: 30).compactMap(\.self).max(), 97)
        XCTAssertEqual(TrailSeries.fit([40, 60], to: 3), [40, 50, 60])
        XCTAssertNil(TrailSeries.fit([40, nil, 60], to: 9)[4])
        XCTAssertEqual(TrailSeries.fit([], to: 3), [nil, nil, nil])
    }

    func testTheTrailGrowsOnceAndThenRests() {
        for style in AppStyle.allCases where style != .horizon {
            var scene = TrailScene(.init(style: style, mood: .hot, ridge: [50, 90, nil, nil, 100], farRidge: [0, 0.5, nil, nil, 1], textColumns: 30, textRows: 40))
            var ticks = 0
            while scene.isMoving { scene.advance(); ticks += 1 }
            XCTAssertLessThan(ticks, 20, "\(style)")
            let grown = scene.draw(width: 160, height: 90)
            scene.settle()
            XCTAssertEqual(scene.draw(width: 160, height: 90), grown, "\(style): the last step is the reading")
            let ground = PixelBitmap.word(style.palette(.hot).ground)
            for y in 0..<39 { for x in 0..<28 where grown[x, y] != ground { return XCTFail("\(style): a mark behind the figures at \(x), \(y)") } }
        }
    }

    /// Ten degrees are as high at the bottom of the scale as at the top.
    func testTheScaleIsLinearAndHoldsItsEnds() {
        XCTAssertEqual(HorizonScene.share(of: 35), 0)
        XCTAssertEqual(HorizonScene.share(of: 200), 1)
        XCTAssertEqual(HorizonScene.share(of: .nan), 0)
        XCTAssertEqual(HorizonScene.share(of: 60) - HorizonScene.share(of: 50), HorizonScene.share(of: 100) - HorizonScene.share(of: 90), accuracy: 0.0001)
    }

    /// Nothing recorded is water, never a valley at 35 degrees.
    func testAHoleInTheTrailIsWater() {
        func bottom(_ ridge: [Double?]) -> [UInt32] {
            var scene = HorizonScene(.init(mood: .cool, celsius: 50, ridge: ridge))
            scene.settle()
            let picture = scene.draw(width: 40, height: 84)
            return (0..<3).map { picture[2, 83 - $0] }
        }
        XCTAssertEqual(Set(bottom([35, 35, 35])).count, 1)
        XCTAssertEqual(Set(bottom([nil, nil, 50])).count, 2)
    }
}
