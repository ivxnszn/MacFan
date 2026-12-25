import XCTest
@testable import MacFanCore

final class BuildReplayRulesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 100)

    private func compiler(_ energy: UInt64 = 4_000, name: String = "swift-frontend") -> [ProcessEnergySample] {
        [ProcessEnergySample(pid: 9, name: name, energyNanojoules: energy, projectRoot: "/tmp/demo", measured: true)]
    }

    func testABuildSurvivesAPauseAndEndsAtItsLastActivity() {
        var rules = BuildReplayRules()
        rules.observe(samples: compiler(), cpuCelsius: 70, slowedSeconds: 10, at: start)
        XCTAssertTrue(rules.visibleBuilds.isEmpty, "One sample is not a build yet")
        rules.observe(samples: compiler(name: "clang"), cpuCelsius: 88, slowedSeconds: 16, at: start.addingTimeInterval(12))
        XCTAssertEqual(rules.visibleBuilds.count, 1)
        XCTAssertNil(rules.visibleBuilds.first?.endedAt)

        rules.observe(samples: [], cpuCelsius: 80, slowedSeconds: 16, at: start.addingTimeInterval(20))
        rules.observe(samples: compiler(), cpuCelsius: 84, slowedSeconds: 18, at: start.addingTimeInterval(30))
        rules.observe(samples: [], cpuCelsius: 60, slowedSeconds: 18, at: start.addingTimeInterval(60))

        XCTAssertEqual(rules.builds.count, 1)
        let build = rules.builds[0]
        XCTAssertEqual(build.endedAt, start.addingTimeInterval(30))
        XCTAssertEqual(build.processNames, ["clang", "swift-frontend"])
        XCTAssertEqual(build.peakCelsius, 88)
        XCTAssertEqual(build.energyNanojoules, 12_000)
        XCTAssertEqual(build.slowedSeconds, 8)
    }

    func testAnIdleCompilerDaemonIsNotABuild() {
        var rules = BuildReplayRules()
        for step in 0..<20 {
            rules.observe(samples: compiler(0, name: "gradle"), cpuCelsius: 50, slowedSeconds: 0, at: start.addingTimeInterval(Double(step) * 5))
        }
        XCTAssertTrue(rules.visibleBuilds.isEmpty)
    }

    func testAMomentaryCompilerIsNotRecorded() {
        var rules = BuildReplayRules()
        rules.observe(samples: compiler(), cpuCelsius: 50, slowedSeconds: 0, at: start)
        rules.observe(samples: [], cpuCelsius: 50, slowedSeconds: 0, at: start.addingTimeInterval(60))
        XCTAssertTrue(rules.builds.isEmpty)
    }

    func testSleepSplitsBuilds() {
        var rules = BuildReplayRules()
        rules.observe(samples: compiler(), cpuCelsius: 50, slowedSeconds: 0, at: start)
        rules.observe(samples: compiler(), cpuCelsius: 50, slowedSeconds: 0, at: start.addingTimeInterval(15))
        rules.observe(samples: compiler(), cpuCelsius: 50, slowedSeconds: 0, at: start.addingTimeInterval(7_200))
        XCTAssertEqual(rules.builds.count, 1)
        XCTAssertEqual(rules.builds.first?.endedAt, start.addingTimeInterval(15))
    }
}
