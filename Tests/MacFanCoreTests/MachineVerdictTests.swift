import XCTest
@testable import MacFanCore

final class MachineVerdictTests: XCTestCase {
    private let project = ProjectEnergyGroup(project: "mobile-app", topProcess: "swift-frontend", watts: 19, processCount: 4, unmeasuredCount: 0)

    private func verdict(_ mood: PixelMood, pressure: Bool = false, rpm: Double? = 5_200, fans: Bool = true, heating: ProjectEnergyGroup? = nil, watts: Double? = 38) -> MachineVerdict {
        MachineVerdict(mood: mood, thermalPressure: pressure, averageFanRPM: rpm, hasFans: fans, heating: heating, systemWatts: watts)
    }

    func testSaysWhoIsHeatingAndWhatTheFansDo() {
        let hot = verdict(.hot, heating: project)
        XCTAssertEqual(hot.title, "Running hot.")
        XCTAssertTrue(hot.reason.hasPrefix("mobile-app uses 50% of the power."), hot.reason)
        XCTAssertTrue(hot.reason.contains("RPM"))
    }

    /// Idle fans must never be described as working.
    func testIdleFansAreCalledStopped() {
        XCTAssertEqual(verdict(.working, rpm: 0).reason, "Fans stopped.")
        XCTAssertEqual(verdict(.cool, rpm: nil, fans: false).reason, "This Mac reports no fan.")
    }

    func testOnlyMacOSPressureIsCalledSlowdown() {
        XCTAssertEqual(verdict(.critical, pressure: true).title, "Slowed by macOS.")
        XCTAssertEqual(verdict(.critical, pressure: false).title, "Very hot.")
    }

    func testNothingIsEstimatedWithoutATemperature() {
        let silent = verdict(.silent, heating: project)
        XCTAssertEqual(silent.title, "Sensor silent.")
        XCTAssertFalse(silent.reason.contains("mobile-app"))
        XCTAssertFalse(silent.reason.contains("RPM"))
    }

    /// Process energy and system power come from different counters. A share
    /// above the whole would be nonsense, so it is not printed.
    func testAnImpossibleShareIsNotPrinted() {
        XCTAssertTrue(verdict(.hot, heating: project, watts: 12).reason.hasPrefix("mobile-app uses the most power."))
        XCTAssertTrue(verdict(.hot, heating: project, watts: nil).reason.hasPrefix("mobile-app uses the most power."))
    }

    func testDatabasesAreNotOpenedInABrowser() {
        func port(_ number: Int) -> ListeningPort { ListeningPort(port: number, pid: 1, processName: "node", project: nil, startTime: 1, ownerUID: 501) }
        XCTAssertTrue(port(3000).opensInBrowser)
        XCTAssertFalse(port(5432).opensInBrowser)
        XCTAssertEqual(port(3000).owner, "node")
    }
}
