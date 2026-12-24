import XCTest
@testable import MacFan

@MainActor
final class BuildReplayTests: XCTestCase {
    func testOpenBuildKeepsOpeningEnergyAndLiveSlowdown() {
        let detector = BuildReplayDetector()
        let start = Date(timeIntervalSince1970: 100)
        let sample = ProcessEnergySample(
            pid: 9,
            name: "swift-frontend",
            energyNanojoules: 4_000,
            workingDirectory: nil,
            projectRoot: "/tmp/demo",
            measured: true
        )
        detector.observe(samples: [sample], cpuCelsius: 70, slowedSeconds: 10, at: start)
        XCTAssertEqual(detector.visibleBuilds.count, 1)
        XCTAssertEqual(detector.visibleBuilds.first?.energyNanojoules, 4_000)
        XCTAssertEqual(detector.visibleBuilds.first?.slowedSeconds, 0)

        detector.observe(samples: [sample], cpuCelsius: 74, slowedSeconds: 16, at: start.addingTimeInterval(5))
        XCTAssertEqual(detector.visibleBuilds.first?.energyNanojoules, 8_000)
        XCTAssertEqual(detector.visibleBuilds.first?.slowedSeconds, 6)
        XCTAssertEqual(detector.visibleBuilds.first?.peakCelsius, 74)

        detector.observe(samples: [], cpuCelsius: 60, slowedSeconds: 18, at: start.addingTimeInterval(10))
        XCTAssertEqual(detector.builds.count, 1)
        XCTAssertEqual(detector.builds.first?.energyNanojoules, 8_000)
        XCTAssertEqual(detector.builds.first?.slowedSeconds, 8)
        XCTAssertNotNil(detector.builds.first?.endedAt)
    }
}
