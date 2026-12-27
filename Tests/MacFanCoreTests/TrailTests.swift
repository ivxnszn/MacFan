import XCTest
@testable import MacFanCore

final class TrailTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func point(_ seconds: TimeInterval, _ value: Double) -> TrailColumns.Point {
        .init(at: start.addingTimeInterval(seconds), value: value)
    }

    func testColumnsKeepSpikesAndFillShortGapsOnly() {
        let end = start.addingTimeInterval(1_000)
        let columns = TrailColumns.make([point(10, 50), point(20, 90), point(30, 52), point(250, 60), point(900, 70)], count: 10, from: start, to: end)
        XCTAssertEqual(columns[0], 90, "a spike inside one column stays visible")
        XCTAssertEqual(try XCTUnwrap(columns[1]), 52 + 8 * 120.0 / 220, accuracy: 0.001, "between two close readings")
        XCTAssertEqual(columns[2], 60)
        XCTAssertEqual(columns[3...8].compactMap(\.self).count, 0, "eleven minutes without a reading are a hole")
        XCTAssertEqual(columns[9], 70)
    }

    func testColumnsSurviveOddInput() {
        XCTAssertEqual(TrailColumns.make([], count: 4, from: start, to: start.addingTimeInterval(60)), [nil, nil, nil, nil])
        XCTAssertEqual(TrailColumns.make([point(0, 1)], count: 0, from: start, to: start.addingTimeInterval(60)), [])
        XCTAssertEqual(TrailColumns.make([point(0, 1)], count: 2, from: start, to: start), [nil, nil])
        let edges = TrailColumns.make([point(-5, 9), point(60, 3), point(61, 9), point(30, .nan)], count: 2, from: start, to: start.addingTimeInterval(60))
        XCTAssertEqual(edges, [nil, 3])
    }

    func testTrendUsesTheReadingBeforeTheReference() throws {
        let trail = [point(0, 60), point(300, 70), point(600, 80)]
        let now = start.addingTimeInterval(900)
        let trend = try XCTUnwrap(TemperatureTrend(current: 84, trail: trail, since: start.addingTimeInterval(310), now: now))
        XCTAssertEqual(trend.delta, 14)
        XCTAssertEqual(trend.minutes, 10)
        XCTAssertFalse(trend.isSteady)
    }

    func testTrendSaysWhenTheTrailIsShorterAndStaysSilentWithoutOne() throws {
        let now = start.addingTimeInterval(130)
        let trend = try XCTUnwrap(TemperatureTrend(current: 61, trail: [point(0, 60)], since: start.addingTimeInterval(-500), now: now))
        XCTAssertEqual(trend.minutes, 2)
        XCTAssertTrue(trend.isSteady)
        XCTAssertNil(TemperatureTrend(current: 61, trail: [], since: start, now: now))
        XCTAssertNil(TemperatureTrend(current: nil, trail: [point(0, 60)], since: start, now: now))
        XCTAssertNil(TemperatureTrend(current: 61, trail: [point(100, 60)], since: start, now: now), "thirty seconds are no trend")
    }

    /// The kept trail is ninety seconds coarse. A burst counts from its click.
    func testABurstIsMeasuredFromItsClick() throws {
        let click = point(600, 88)
        func trend(_ current: Double, after seconds: TimeInterval) -> TemperatureTrend? {
            TemperatureTrend(current: current, trail: [click], since: click.at, now: click.at.addingTimeInterval(seconds), shortest: 15)
        }
        XCTAssertNil(trend(88, after: 5))
        XCTAssertEqual(try XCTUnwrap(trend(82, after: 40)).delta, -6)
    }

    func testVitalsKeepTheHighestOfEachColumnAndTheLastTenMinutes() {
        var trail = VitalsTrail()
        XCTAssertEqual(trail.series(\.cpu), [Double?](repeating: nil, count: VitalsTrail.count))
        trail.record(.init(cpu: 20, gpu: nil, memory: 40, watts: 10), at: start)
        trail.record(.init(cpu: 80, gpu: 5, memory: 39, watts: nil), at: start.addingTimeInterval(4))
        trail.record(.init(cpu: 30, gpu: 6, memory: 41, watts: 12), at: start.addingTimeInterval(8))
        XCTAssertEqual(trail.series(\.cpu).last, 80)
        XCTAssertEqual(trail.series(\.gpu).last, 6)
        XCTAssertEqual(trail.series(\.watts).last, 12)
        for index in 1...60 { trail.record(.init(cpu: Double(index), gpu: nil, memory: 40, watts: nil), at: start.addingTimeInterval(Double(index) * 15)) }
        XCTAssertEqual(trail.series(\.cpu).count, VitalsTrail.count)
        XCTAssertEqual(trail.series(\.cpu).first, 21)
        XCTAssertEqual(trail.series(\.cpu).last, 60)
    }

    func testALateReadingIsNoHoleButSleepIs() {
        var trail = VitalsTrail()
        trail.record(.init(cpu: 10, gpu: nil, memory: 40, watts: nil), at: start)
        trail.record(.init(cpu: 20, gpu: nil, memory: 40, watts: nil), at: start.addingTimeInterval(30))
        XCTAssertEqual(Array(trail.series(\.cpu).suffix(3)), [10, 10, 20])
        trail.record(.init(cpu: 30, gpu: nil, memory: 40, watts: nil), at: start.addingTimeInterval(120))
        XCTAssertEqual(Array(trail.series(\.cpu).suffix(4)), [nil, nil, nil, 30])
        trail.record(.init(cpu: 40, gpu: nil, memory: 40, watts: nil), at: start.addingTimeInterval(90_000))
        XCTAssertEqual(trail.series(\.cpu).compactMap(\.self), [40], "a night asleep empties the ten minutes")
        trail.record(.init(cpu: 50, gpu: nil, memory: 40, watts: nil), at: start)
        XCTAssertEqual(trail.series(\.cpu).compactMap(\.self), [50], "a clock set back starts over")
    }
}
