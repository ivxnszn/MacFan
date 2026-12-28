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

    /// The fans have their own line, so a temperature that moves takes their place.
    func testAChangeReplacesTheSpeedOfTheFans() {
        let moving = MachineVerdict(mood: .hot, thermalPressure: false, averageFanRPM: 5_200, hasFans: true, heating: nil, systemWatts: nil, change: "+4° in 10 min")
        XCTAssertEqual(moving.reason, "+4°\u{00A0}in\u{00A0}10\u{00A0}min.")
    }

    func testAPastMomentSaysOnlyWhatWasWrittenDown() {
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        let build = Moment(at: at, celsius: 88, watts: 40, projects: [.init(name: "mobile-app", process: "swift-frontend", watts: 20)])
        let known = MachineVerdict(past: 88, moment: build, wasSlowed: false)
        XCTAssertEqual(known.title, "It was running hot.")
        XCTAssertTrue(known.reason.hasPrefix("mobile-app was using 20"), known.reason)
        XCTAssertTrue(known.reason.contains(" of 40"), known.reason)
        XCTAssertEqual(MachineVerdict(past: 88, moment: nil, wasSlowed: true).title, "macOS was slowing it.")
        XCTAssertEqual(MachineVerdict(past: 88, moment: nil, wasSlowed: false).reason, "No project was recorded then.")
        XCTAssertEqual(MachineVerdict(past: nil, moment: build, wasSlowed: false).title, "Nothing recorded.")
    }

    func testDatabasesAreNotOpenedInABrowser() {
        func port(_ number: Int) -> ListeningPort { ListeningPort(port: number, pid: 1, processName: "node", project: nil, startTime: 1, ownerUID: 501) }
        XCTAssertTrue(port(3000).opensInBrowser)
        XCTAssertFalse(port(5432).opensInBrowser)
        XCTAssertEqual(port(3000).owner, "node")
    }
}
