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

    func testUnmeasuredProcessesStayVisibleInProjectGroups() {
        let groups = ProjectEnergyGrouping.groups(from: [
            ProcessEnergySample(pid: 1, name: "swift-frontend", energyNanojoules: 2_000, workingDirectory: "/tmp/demo", projectRoot: "/tmp/demo", measured: true),
            ProcessEnergySample(pid: 2, name: "WindowServer", energyNanojoules: nil, workingDirectory: nil, projectRoot: nil, measured: false)
        ])
        XCTAssertEqual(groups.first?.project, "demo")
        XCTAssertEqual(groups.first?.energyNanojoules, 2_000)
        XCTAssertEqual(groups.last?.unmeasuredCount, 1)
    }

    func testBuildProcessDetectionAndThrottleCopy() {
        XCTAssertTrue(CoderDiagnostics.isBuildProcess("/usr/bin/swift-frontend"))
        XCTAssertTrue(CoderDiagnostics.isBuildProcess("cargo"))
        XCTAssertFalse(CoderDiagnostics.isBuildProcess("Safari"))
        XCTAssertEqual(CoderDiagnostics.durationText(160), "2 min 40 s")
        XCTAssertTrue(CoderDiagnostics.throttleSummary(slowedSeconds: 160).contains("2 min 40 s"))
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
}
