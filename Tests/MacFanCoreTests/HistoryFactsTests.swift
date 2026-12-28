import XCTest
@testable import MacFanCore

final class HistoryFactsTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_766_600_000)

    private func sample(_ seconds: TimeInterval, _ celsius: Double?, mode: FanMode = .system) -> TelemetrySample {
        TelemetrySample(
            timestamp: start.addingTimeInterval(seconds), hottestCelsius: celsius, cpuCelsius: celsius, gpuCelsius: nil,
            averageActualRPM: 2_000, averageFirmwareTargetRPM: nil, averageMacFanTargetRPM: nil, mode: mode, capability: .monitoring
        )
    }

    private func facts(_ samples: [TelemetrySample], slowdowns: [ThrottleEpisode] = [], length: TimeInterval = 3_600) -> HistoryFacts {
        HistoryFacts.make(samples: samples, builds: [], slowdowns: slowdowns, from: start, to: start.addingTimeInterval(length), longestGap: 120, hardwareMaximumRPM: 6_800)
    }

    func testAnEmptyHistoryClaimsNothing() {
        XCTAssertEqual(facts([]), .empty)
    }

    func testAnAverageWaitsForTenMinutesButThePeakDoesNot() {
        let young = facts((0..<10).map { sample(Double($0) * 30, 70) })
        XCTAssertNil(young.average)
        XCTAssertNil(young.advice)
        XCTAssertEqual(young.peak?.celsius, 70)
        let old = facts((0..<40).map { sample(Double($0) * 30, $0 == 12 ? 90 : 50) })
        XCTAssertEqual(old.average ?? 0, 51, accuracy: 0.2)
        XCTAssertEqual(old.peak, .init(at: start.addingTimeInterval(360), celsius: 90))
        XCTAssertEqual(old.recordedSeconds, 40 * 30, accuracy: 0.001)
        XCTAssertGreaterThan(old.coolShare ?? 0, 0.95)
    }

    /// Only the part inside the range counts, and a slowdown can still be going on.
    func testASlowdownIsCutToTheRange() {
        let before = ThrottleEpisode(startedAt: start.addingTimeInterval(-100), endedAt: start.addingTimeInterval(50), peakStateRaw: 2)
        let running = ThrottleEpisode(startedAt: start.addingTimeInterval(3_500), endedAt: nil, peakStateRaw: 2)
        XCTAssertEqual(facts([], slowdowns: [before, running]).slowedSeconds, 150, accuracy: 0.001)
    }

    func testControlledTimeNeverCrossesAHole() {
        let samples = [sample(0, 60, mode: .max), sample(60, 60, mode: .max), sample(120, 60), sample(180, 60, mode: .max), sample(900, 60, mode: .max)]
        let spans = facts(samples).controlled.map { $0.lowerBound.timeIntervalSince(start)...$0.upperBound.timeIntervalSince(start) }
        XCTAssertEqual(spans, [0...60, 180...180, 900...900])
    }

    /// Five minutes between two buckets are not five minutes of waiting.
    func testLargeBucketsNeverBlameTheFans() {
        func bucket(_ minute: Double, _ celsius: Double, _ rpm: Double) -> TelemetrySample {
            TelemetrySample(
                timestamp: start.addingTimeInterval(minute * 60), hottestCelsius: celsius, cpuCelsius: celsius, gpuCelsius: nil,
                averageActualRPM: rpm, averageFirmwareTargetRPM: nil, averageMacFanTargetRPM: nil, mode: .system, capability: .ready
            )
        }
        let coarse = [bucket(0, 60, 2_000), bucket(5, 90, 2_000), bucket(10, 90, 6_700), bucket(15, 60, 2_000)]
        XCTAssertNil(InsightsEngine.recapAdvice(history: coarse, hardwareMaximumRPM: 6_800, now: start.addingTimeInterval(1_200)).flatMap { advice in
            if case .slowFans = advice { true } else { nil }
        })
        let fine = (0..<40).map { bucket(Double($0) / 4, $0 < 4 ? 60 : 90, $0 < 24 ? 2_000 : 6_700) }
        XCTAssertEqual(InsightsEngine.recapAdvice(history: fine, hardwareMaximumRPM: 6_800, now: start.addingTimeInterval(600)), .slowFans(300))
    }

    /// Buckets begin at round times. The columns of a range begin when it is opened.
    func testAColumnAnswersForItsWholeBucket() {
        let from = Date(timeIntervalSince1970: 7_200 * 1_000 + 1_800)
        let trail = PanoramaTrail(samples: [], from: from, to: from.addingTimeInterval(7_200 * 12), count: 12, maximumRPM: nil, longestGap: 21_600, bucket: 7_200, live: 60)
        XCTAssertEqual(trail.span(of: 0), Date(timeIntervalSince1970: 7_200 * 1_001)..<Date(timeIntervalSince1970: 7_200 * 1_002))
        let day = PanoramaTrail(start: Date(timeIntervalSince1970: 86_400), end: Date(timeIntervalSince1970: 172_800), celsius: [Double?](repeating: 50, count: 288), fans: [], isLive: false, bucket: 300)
        XCTAssertEqual(day.span(of: 3), Date(timeIntervalSince1970: 87_300)..<Date(timeIntervalSince1970: 87_600))
    }

    func testTicksAreRoundAndFewEnough() throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        for hours in [1.0, 6, 24, 168, 720] {
            let ticks = TimeTicks.make(from: start, to: start.addingTimeInterval(hours * 3_600), calendar: paris)
            XCTAssertLessThanOrEqual(ticks.count, 8, "\(hours) h")
            XCTAssertGreaterThanOrEqual(ticks.count, 3, "\(hours) h")
            XCTAssertEqual(ticks, ticks.sorted())
            XCTAssertTrue(ticks.allSatisfy { paris.component(.second, from: $0) == 0 && paris.component(.minute, from: $0) % 5 == 0 })
        }
        XCTAssertTrue(TimeTicks.make(from: start, to: start).isEmpty)
    }

    /// The day with 23 hours keeps its midnight.
    func testADayOfTwentyThreeHoursKeepsItsMidnight() throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let from = try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 3, day: 26)))
        let ticks = TimeTicks.make(from: from, to: from.addingTimeInterval(6 * 86_400), calendar: paris)
        XCTAssertTrue(ticks.allSatisfy { paris.component(.hour, from: $0) == 0 })
        XCTAssertEqual(ticks.count, 7, "a lost hour does not lose a day")
    }
}
