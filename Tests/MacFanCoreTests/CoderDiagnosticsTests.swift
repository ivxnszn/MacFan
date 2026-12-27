import XCTest
@testable import MacFanCore

final class CoderDiagnosticsTests: XCTestCase {
    func testGitRootWalksUpToTheMarker() {
        let root = CoderDiagnostics.gitRoot(
            startingAt: "/tmp/demo/Sources/App",
            hasGitMarker: { $0 == "/tmp/demo" },
            parent: { path in
                let parent = (path as NSString).deletingLastPathComponent
                return parent == path ? nil : parent
            }
        )
        XCTAssertEqual(root, "/tmp/demo")
    }

    func testZeroWattsAreTreatedAsUnavailable() {
        XCTAssertNil(CoderDiagnostics.liveWatts(0))
        XCTAssertNil(CoderDiagnostics.liveWatts(nil))
        XCTAssertEqual(CoderDiagnostics.firstLivePower(readings: ["PSTR": 0, "PDTR": 18.5])?.key, "PDTR")
        XCTAssertEqual(CoderDiagnostics.firstLivePower(readings: ["PSTR": 0, "PDTR": 18.5])?.watts, 18.5)
    }

    func testTerminationRequiresSameUserAndMatchingStartTime() {
        XCTAssertTrue(CoderDiagnostics.canTerminate(ownerUID: 501, currentUID: 501, confirmedStart: 10, observedStart: 10.2))
        XCTAssertFalse(CoderDiagnostics.canTerminate(ownerUID: 0, currentUID: 501, confirmedStart: 10, observedStart: 10))
        XCTAssertFalse(CoderDiagnostics.canTerminate(ownerUID: 501, currentUID: 501, confirmedStart: 10, observedStart: 40))
    }

    private func sample(_ pid: Int32, _ name: String, start: TimeInterval = 1, energy: UInt64?, root: String? = nil, app: String? = nil) -> ProcessEnergySample {
        ProcessEnergySample(pid: pid, name: name, startTime: start, energyNanojoules: energy, projectRoot: root, appName: app, measured: energy != nil)
    }

    func testEnergyIsGroupedByProjectThenAppThenProcess() {
        let groups = ProjectEnergyGrouping.groups(from: [
            sample(1, "swift-frontend", energy: 30_000_000_000, root: "/tmp/demo"),
            sample(2, "node", energy: 10_000_000_000, root: "/tmp/demo"),
            sample(3, "Google Chrome Helper", energy: 5_000_000_000, app: "Google Chrome"),
            sample(4, "mds_stores", energy: nil)
        ], elapsed: 5)
        XCTAssertEqual(groups.map(\.project), ["demo", "Google Chrome", "mds_stores"])
        XCTAssertEqual(groups[0].watts ?? 0, 8, accuracy: 0.001)
        XCTAssertEqual(groups[0].topProcess, "swift-frontend")
        XCTAssertEqual(groups[0].processCount, 2)
        XCTAssertNil(groups[2].watts, "An unreadable process is unknown, not zero")
        XCTAssertEqual(groups[2].unmeasuredCount, 1)
        XCTAssertEqual(ProjectEnergyGrouping.heating(groups, limit: 5).map(\.project), ["demo", "Google Chrome"])
    }

    func testABarIsAShareOfTheWholeMac() {
        let groups = [("app", 6.0), ("docker", 2)].map {
            ProjectEnergyGroup(project: $0.0, topProcess: $0.0, watts: $0.1, processCount: 1, unmeasuredCount: 0)
        }
        XCTAssertEqual(ProjectEnergyGrouping.share(of: groups[0], among: groups, systemWatts: 24), 0.25, accuracy: 0.001)
        XCTAssertEqual(ProjectEnergyGrouping.share(of: groups[0], among: groups, systemWatts: nil), 0.75, accuracy: 0.001)
        XCTAssertEqual(ProjectEnergyGrouping.share(of: groups[0], among: groups, systemWatts: 3), 0.75, accuracy: 0.001, "a late reading of the whole never makes a bar overflow")
        XCTAssertEqual(ProjectEnergyGrouping.share(of: groups[0], among: [], systemWatts: nil), 0)
    }

    func testWattsWaitForASecondSample() {
        let groups = ProjectEnergyGrouping.groups(from: [sample(1, "node", energy: 9_000)], elapsed: nil)
        XCTAssertNil(groups[0].watts)
        XCTAssertTrue(ProjectEnergyGrouping.heating(groups, limit: 5).isEmpty)
    }

    func testBuildProcessDetectionAndThrottleCopy() {
        XCTAssertTrue(CoderDiagnostics.isBuildProcess("/usr/bin/swift-frontend"))
        XCTAssertTrue(CoderDiagnostics.isBuildProcess("cargo"))
        XCTAssertFalse(CoderDiagnostics.isBuildProcess("Safari"))
        XCTAssertFalse(CoderDiagnostics.isBuildProcess("node"), "A dev server is not a build")
        XCTAssertTrue(CoderDiagnostics.throttleSummary(slowedSeconds: 160).contains("2 min 40 s"))
        XCTAssertTrue(CoderDiagnostics.throttleSummary(slowedSeconds: 160).contains("Thermal slowdown"))
    }

    func testEnergyUsesTheChangeBetweenSamples() {
        var delta = EnergyDelta()
        let start = Date(timeIntervalSince1970: 1_000)
        let first = delta.advance([sample(9, "swift-frontend", energy: 5_000)], at: start)
        XCTAssertEqual(first.samples.first?.energyNanojoules, 0)
        XCTAssertNil(first.elapsed)
        let second = delta.advance([
            sample(9, "swift-frontend", energy: 8_000),
            sample(10, "clang", start: 1_002, energy: 700),
            sample(11, "Finder", start: 20, energy: 90_000)
        ], at: start.addingTimeInterval(5))
        XCTAssertEqual(second.elapsed, 5)
        XCTAssertEqual(second.samples[0].energyNanojoules, 3_000)
        XCTAssertEqual(second.samples[1].energyNanojoules, 700, "A compiler born since the last sample counts whole")
        XCTAssertEqual(second.samples[2].energyNanojoules, 0, "An old process seen for the first time has no known rate")
    }

    func testRecycledProcessIdentifierDoesNotInheritEnergy() {
        var delta = EnergyDelta()
        let start = Date(timeIntervalSince1970: 1_000)
        _ = delta.advance([sample(9, "node", start: 10, energy: 1_000)], at: start)
        let next = delta.advance([sample(9, "rustc", start: 1_003, energy: 5_000)], at: start.addingTimeInterval(5))
        XCTAssertEqual(next.samples[0].energyNanojoules, 5_000)
    }

    func testSleepIsNotCountedAsWork() {
        var delta = EnergyDelta()
        let start = Date(timeIntervalSince1970: 1_000)
        _ = delta.advance([sample(9, "node", energy: 1_000)], at: start)
        XCTAssertNil(delta.advance([sample(9, "node", energy: 2_000)], at: start.addingTimeInterval(3_600)).elapsed)
    }

    func testSystemServicesAndAppNames() {
        XCTAssertTrue(CoderDiagnostics.isSystemExecutable("/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"))
        XCTAssertTrue(CoderDiagnostics.isSystemExecutable("/usr/libexec/rapportd"))
        XCTAssertFalse(CoderDiagnostics.isSystemExecutable("/opt/homebrew/bin/node"))
        XCTAssertFalse(CoderDiagnostics.isSystemExecutable("/usr/bin/python3"))
        XCTAssertEqual(CoderDiagnostics.appName(forExecutable: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"), "Google Chrome")
        XCTAssertNil(CoderDiagnostics.appName(forExecutable: "/opt/homebrew/bin/node"))
    }

    func testReportGoesStaleWhenTheAppCloses() {
        let now = Date(timeIntervalSince1970: 10_000)
        func report(age: TimeInterval) -> MacFanCLIReport {
            MacFanCLIReport(
                schemaVersion: 1, generatedAt: now.addingTimeInterval(-age), cpuCelsius: 91, fanRPM: 5_200, systemWatts: 38,
                thermalState: .serious, throttledSecondsLast24h: 160,
                projects: [ProjectEnergyGroup(project: "demo", topProcess: "swift-frontend", watts: 19.8, processCount: 4, unmeasuredCount: 0)],
                ports: [ListeningPort(port: 3000, pid: 4, processName: "node", project: "demo", startTime: 1, ownerUID: 501)],
                builds: []
            )
        }
        XCTAssertTrue(report(age: 30).isFresh(now: now))
        XCTAssertFalse(report(age: 600).isFresh(now: now))
        XCTAssertFalse(report(age: -600).isFresh(now: now))
        XCTAssertEqual(MacFanStatusText.short(report(age: 1)), "91°C · 38 W · demo · slowed by macOS")
        let text = MacFanStatusText.explanation(report(age: 1))
        XCTAssertTrue(text.contains("demo (swift-frontend) 19.8 W"))
        XCTAssertTrue(text.contains(":3000 demo"))
        XCTAssertTrue(text.contains("2 min 40 s"))
    }

    func testFirmwareLimitedStillAllowsAnExplicitControlAttempt() {
        XCTAssertTrue(ControlCapability.firmwareLimited.canAttemptControl)
        XCTAssertFalse(ControlCapability.firmwareLimited.canControl)
        XCTAssertFalse(ControlCapability.helperUnavailable.canAttemptControl)
        XCTAssertFalse(ControlCapability.externalController.canAttemptControl)
        XCTAssertTrue(ControlCapability.ready.canAttemptControl)
    }

    func testHardwareProfileSchemaRejectsPersonalOrBrokenFiles() {
        let good = MacHardwareProfile(
            schemaVersion: 1,
            modelIdentifier: "Mac15,6",
            sensors: [.init(key: "TCMz", name: "CPU")],
            fans: [.init(index: 0, name: "Left")]
        )
        XCTAssertTrue(MacHardwareProfile.validate(good))
        var bad = good
        bad.sensors.append(.init(key: "TCMz", name: "CPU again"))
        XCTAssertFalse(MacHardwareProfile.validate(bad))
    }

    /// Runs on every profile people send, so its messages speak to them.
    func testContributedProfilesAreReadyToShip() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Profiles")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        for file in files {
            let model = file.deletingPathExtension().lastPathComponent
            let profile = try JSONDecoder().decode(MacHardwareProfile.self, from: Data(contentsOf: file))
            XCTAssertEqual(profile.modelIdentifier, model, "\(model): name the file after its modelIdentifier")
            XCTAssertNotNil(MacHardwareProfile.named(model, in: folder), "\(model): a key is repeated, a name is empty, or a key does not have four characters")
            XCTAssertLessThanOrEqual(profile.sensors.count, MacHardwareProfile.sensorLimit, "\(model): keep the \(MacHardwareProfile.sensorLimit) most useful sensors")
            for sensor in profile.sensors {
                XCTAssertNotEqual(sensor.name, sensor.key, "\(model): name \(sensor.key), or delete its line")
            }
        }
    }

    func testAProfileOnlyNamesItsOwnModel() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let profile = MacHardwareProfile(
            schemaVersion: 1,
            modelIdentifier: "Mac15,6",
            sensors: [.init(key: "TCMz", name: "CPU hot spot")],
            fans: [.init(index: 1, name: "Right fan")]
        )
        let json = try XCTUnwrap(profile.json)
        try json.write(to: folder.appendingPathComponent("Mac15,6.json"))
        try json.write(to: folder.appendingPathComponent("Mac14,2.json"))
        try Data("{".utf8).write(to: folder.appendingPathComponent("Mac16,1.json"))

        let found = try XCTUnwrap(MacHardwareProfile.named("Mac15,6", in: folder))
        XCTAssertEqual(found.sensorName("TCMz"), "CPU hot spot")
        XCTAssertNil(found.sensorName("Tp0P"))
        XCTAssertEqual(found.fanName(1), "Right fan")
        XCTAssertNil(MacHardwareProfile.named("Mac14,2", in: folder), "The file of another model")
        XCTAssertNil(MacHardwareProfile.named("Mac16,1", in: folder), "A broken file")
        XCTAssertNil(MacHardwareProfile.named("Mac16,5", in: folder), "No file")
        XCTAssertNil(MacHardwareProfile.named("Mac15,6", in: nil))
    }

    func testContributingOpensTheRightPage() {
        let profile = MacHardwareProfile(schemaVersion: 1, modelIdentifier: "Mac15,6", sensors: [], fans: [])
        XCTAssertEqual(
            profile.contributionURL(alreadyNamed: false)?.absoluteString,
            "https://github.com/ivxnszn/MacFan/new/main/Profiles?filename=Mac15,6.json"
        )
        XCTAssertEqual(
            profile.contributionURL(alreadyNamed: true)?.absoluteString,
            "https://github.com/ivxnszn/MacFan/edit/main/Profiles/Mac15,6.json"
        )
    }
}
