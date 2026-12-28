import XCTest
@testable import MacFan

final class InsightsEngineTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)
    private var previousLanguage: String?

    override func setUp() {
        super.setUp()
        previousLanguage = UserDefaults.standard.string(forKey: "macfan.language")
        UserDefaults.standard.set("english", forKey: "macfan.language")
    }

    override func tearDown() {
        if let previousLanguage {
            UserDefaults.standard.set(previousLanguage, forKey: "macfan.language")
        } else {
            UserDefaults.standard.removeObject(forKey: "macfan.language")
        }
        super.tearDown()
    }

    private func sample(offset: TimeInterval, temperature: Double?, rpm: Double? = nil, mode: FanMode = .system) -> TelemetrySample {
        TelemetrySample(
            timestamp: base.addingTimeInterval(offset),
            hottestCelsius: temperature,
            cpuCelsius: temperature,
            gpuCelsius: nil,
            averageActualRPM: rpm,
            averageFirmwareTargetRPM: nil,
            averageMacFanTargetRPM: nil,
            mode: mode,
            capability: .ready
        )
    }

    func testSecondsAboveCountsOnlyHotDwell() {
        let history = [
            sample(offset: 0, temperature: 85),
            sample(offset: 30, temperature: 85),
            sample(offset: 60, temperature: 40)
        ]
        let seconds = InsightsEngine.secondsAbove(80, history: history, now: base.addingTimeInterval(300))
        XCTAssertEqual(seconds, 60, accuracy: 0.001)
    }

    func testSecondsAboveCapsAcrossHistoryGaps() {
        let history = [
            sample(offset: 0, temperature: 85),
            sample(offset: 2 * 3_600, temperature: 40)
        ]
        let seconds = InsightsEngine.secondsAbove(80, history: history, now: base.addingTimeInterval(3 * 3_600))
        XCTAssertEqual(seconds, 30, accuracy: 0.001, "A two-hour hole must not count as two hot hours")
    }

    func testHotTimeUsesTheCPUAndNotTheHottestDie() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let sample = TelemetrySample(
            timestamp: base,
            hottestCelsius: 96,
            cpuCelsius: 74,
            gpuCelsius: 96,
            averageActualRPM: 3_000,
            averageFirmwareTargetRPM: nil,
            averageMacFanTargetRPM: nil,
            mode: .system,
            capability: .monitoring
        )
        XCTAssertEqual(InsightsEngine.secondsAbove(80, history: [sample], now: base.addingTimeInterval(60)), 0, accuracy: 0.001)
    }

    func testFanResponseLatency() {
        let history = [
            sample(offset: 0, temperature: 60, rpm: 2_500),
            sample(offset: 10, temperature: 82, rpm: 3_000),
            sample(offset: 19, temperature: 84, rpm: 6_500)
        ]
        let delay = InsightsEngine.fanResponseSeconds(history: history, hardwareMaximumRPM: 6_800)
        XCTAssertEqual(delay ?? -1, 9, accuracy: 0.001)
    }

    func testFanResponseNilWhenFansNeverApproachMax() {
        let history = [
            sample(offset: 0, temperature: 82, rpm: 3_000),
            sample(offset: 30, temperature: 84, rpm: 4_000)
        ]
        XCTAssertNil(InsightsEngine.fanResponseSeconds(history: history, hardwareMaximumRPM: 6_800))
    }

    func testFanResponseDoesNotBridgeAHistoryGap() {
        let history = [
            sample(offset: 0, temperature: 84, rpm: 3_000),
            sample(offset: 3_600, temperature: 60, rpm: 6_500)
        ]
        XCTAssertNil(InsightsEngine.fanResponseSeconds(history: history, hardwareMaximumRPM: 6_800))
    }

    func testFanResponseExpiresUntilTheHeatEpisodeCools() {
        let history = [
            sample(offset: 0, temperature: 84, rpm: 3_000),
            sample(offset: 240, temperature: 86, rpm: 4_000),
            sample(offset: 360, temperature: 85, rpm: 6_500)
        ]
        XCTAssertNil(InsightsEngine.fanResponseSeconds(history: history, hardwareMaximumRPM: 6_800))
    }

    func testExactRollupDurationsOverrideBucketAverage() {
        var rollup = sample(offset: 0, temperature: 72, rpm: 3_000, mode: .system)
        rollup.recordedCoverageSeconds = 300
        rollup.thermalBandDurations = [.violet: 240, .amber: 45, .hot: 15]
        rollup.modeDurations = [.system: 120, .smartBoost: 180]

        XCTAssertEqual(
            InsightsEngine.secondsAbove(80, history: [rollup], now: base.addingTimeInterval(300)),
            60,
            accuracy: 0.001
        )
    }
}
