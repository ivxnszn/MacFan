import XCTest
@testable import MacFanCore

final class RecapAdviceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_766_600_000)

    private func samples(_ celsius: [Double], every seconds: TimeInterval = 30, rpm: Double = 2_000) -> [TelemetrySample] {
        celsius.enumerated().map { index, value in
            TelemetrySample(
                timestamp: start.addingTimeInterval(Double(index) * seconds),
                hottestCelsius: value,
                cpuCelsius: value,
                gpuCelsius: nil,
                averageActualRPM: rpm,
                averageFirmwareTargetRPM: nil,
                averageMacFanTargetRPM: nil,
                mode: .system,
                capability: .monitoring
            )
        }
    }

    private func advice(_ history: [TelemetrySample]) -> RecapAdvice? {
        InsightsEngine.recapAdvice(
            history: history,
            hardwareMaximumRPM: 6_800,
            now: history.last?.timestamp ?? start
        )
    }

    func testAHotBuildWithoutFullFansIsNotReportedAsAFault() {
        // Ten hot minutes with the fans at 2,000 RPM: normal in Auto.
        XCTAssertNil(advice(samples(Array(repeating: 88, count: 20) + Array(repeating: 72, count: 20))))
    }

    func testLongHeatIsReportedWithItsDuration() {
        guard case .longHeat(let seconds) = advice(samples(Array(repeating: 88, count: 80))) else {
            return XCTFail("Forty hot minutes should be reported")
        }
        XCTAssertEqual(seconds, 79 * 30, accuracy: 1)
    }

    func testSlowFansNeedAMeasuredDelay() {
        var history = samples(Array(repeating: 90, count: 12))
        let late = samples([90], rpm: 6_700)[0]
        history[8] = TelemetrySample(
            timestamp: history[8].timestamp,
            hottestCelsius: 90, cpuCelsius: 90, gpuCelsius: nil,
            averageActualRPM: late.averageActualRPM,
            averageFirmwareTargetRPM: nil, averageMacFanTargetRPM: nil,
            mode: .system, capability: .monitoring
        )
        XCTAssertEqual(advice(history), .slowFans(240))
    }

    func testCoolShareIsTheRealShareOfRecordedTime() throws {
        let history = samples(Array(repeating: 50, count: 30) + Array(repeating: 65, count: 30) + Array(repeating: 75, count: 21))
        let share = try XCTUnwrap(InsightsEngine.coolShare(history: history))
        XCTAssertEqual(share, 0.75, accuracy: 0.01)
        XCTAssertNil(InsightsEngine.coolShare(history: []))
    }

    func testEveryHotEpisodeIsCounted() {
        let history = samples((0..<12).flatMap { _ in [88.0, 70] })
        XCTAssertEqual(InsightsEngine.hotEpisodeCount(history: history), 12)
        // Wobbling around the line stays one episode.
        XCTAssertEqual(InsightsEngine.hotEpisodeCount(history: samples([81, 79, 81, 79, 81])), 1)
    }
}
