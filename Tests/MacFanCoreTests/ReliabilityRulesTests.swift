import XCTest
@testable import MacFanCore

final class ReliabilityRulesTests: XCTestCase {
    func testCapabilityPollNeverStartsPreflight() {
        XCTAssertFalse(
            PreflightPolicy.shouldStart(
                trigger: .capabilityPoll,
                preflightPassed: false,
                inProgress: false,
                consecutiveFailures: 0,
                lastAttempt: nil,
                now: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    func testExplicitRequestStartsPreflightWhenIdle() {
        XCTAssertTrue(
            PreflightPolicy.shouldStart(
                trigger: .explicitControlRequest,
                preflightPassed: false,
                inProgress: false,
                consecutiveFailures: 0,
                lastAttempt: nil,
                now: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    func testPreflightBackoffGrowsAndCaps() {
        XCTAssertEqual(PreflightPolicy.backoff(afterFailures: 1), 30)
        XCTAssertEqual(PreflightPolicy.backoff(afterFailures: 2), 60)
        XCTAssertEqual(PreflightPolicy.backoff(afterFailures: 3), 120)
        XCTAssertEqual(PreflightPolicy.backoff(afterFailures: 20), PreflightPolicy.maximumBackoff)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(
            PreflightPolicy.shouldStart(
                trigger: .explicitControlRequest,
                preflightPassed: false,
                inProgress: false,
                consecutiveFailures: 1,
                lastAttempt: now.addingTimeInterval(-10),
                now: now
            )
        )
        XCTAssertFalse(
            PreflightPolicy.shouldStart(
                trigger: .explicitControlRequest,
                preflightPassed: false,
                inProgress: false,
                consecutiveFailures: PreflightPolicy.maximumAttempts,
                lastAttempt: now.addingTimeInterval(-10_000),
                now: now
            )
        )
    }

    func testKeepCoolRearmsUnlessManualAuto() {
        XCTAssertTrue(
            ComfortCoolingPolicy.shouldRearm(
                preferenceEnabled: true,
                suppressedByManualAuto: false,
                capabilityAllowsControlAttempt: true,
                activeModeIsSystem: true,
                hasPendingMode: false
            )
        )
        XCTAssertFalse(
            ComfortCoolingPolicy.shouldRearm(
                preferenceEnabled: true,
                suppressedByManualAuto: true,
                capabilityAllowsControlAttempt: true,
                activeModeIsSystem: true,
                hasPendingMode: false
            )
        )
        XCTAssertFalse(
            ComfortCoolingPolicy.shouldRearm(
                preferenceEnabled: true,
                suppressedByManualAuto: false,
                capabilityAllowsControlAttempt: false,
                activeModeIsSystem: true,
                hasPendingMode: false
            )
        )
        XCTAssertFalse(
            ComfortCoolingPolicy.shouldRearm(
                preferenceEnabled: true,
                suppressedByManualAuto: false,
                capabilityAllowsControlAttempt: true,
                activeModeIsSystem: true,
                hasPendingMode: false,
                blockedByFailedAttempt: true
            )
        )
        XCTAssertFalse(
            ComfortCoolingPolicy.shouldRearm(
                preferenceEnabled: true,
                suppressedByManualAuto: false,
                capabilityAllowsControlAttempt: true,
                activeModeIsSystem: true,
                hasPendingMode: false,
                retryAfter: Date(timeIntervalSince1970: 20),
                now: Date(timeIntervalSince1970: 10)
            )
        )
    }

    func testRestoreRequiresNoPendingFlag() {
        XCTAssertTrue(RestoreConfirmation.succeeded(hardwareRestored: true, restorePending: false))
        XCTAssertFalse(RestoreConfirmation.succeeded(hardwareRestored: true, restorePending: true))
        XCTAssertFalse(RestoreConfirmation.succeeded(hardwareRestored: false, restorePending: false))
        XCTAssertFalse(
            RestoreConfirmation.succeededWithoutHardware(hadActiveOverride: false, restorePending: true)
        )
        XCTAssertTrue(
            RestoreConfirmation.succeededWithoutHardware(hadActiveOverride: false, restorePending: false)
        )
    }

    func testHotBandAloneIsNotThrottling() {
        XCTAssertFalse(ThermalStatusCopy.popoverClaimsThrottling(thermalStateRaw: 0, bandIsHot: true))
        XCTAssertTrue(ThermalStatusCopy.popoverClaimsThrottling(thermalStateRaw: 2, bandIsHot: false))
        XCTAssertEqual(ThermalStatusCopy.systemHeaderTitle(thermalStateRaw: nil), "Waiting for thermal state")
        XCTAssertEqual(ThermalStatusCopy.systemHeaderTitle(thermalStateRaw: 0), "Your Mac is running normally")
        XCTAssertEqual(ThermalStatusCopy.systemHeaderTitle(thermalStateRaw: 1), "macOS reports a fair thermal state")
        XCTAssertEqual(ThermalStatusCopy.systemHeaderTitle(thermalStateRaw: 2), "macOS reports thermal pressure")
        XCTAssertEqual(ThermalStatusCopy.healthDot(thermalStateRaw: nil), .unknown)
        XCTAssertEqual(ThermalStatusCopy.healthDot(thermalStateRaw: 0), .nominal)
    }

    func testDynamicSensorsFilterTypeBeforeCap() {
        var types: [String: String] = [:]
        var keys: [String] = []
        for index in 0..<48 {
            let key = String(format: "T%03d", index)
            keys.append(key)
            types[key] = "ui8 "
        }
        keys.append("Tp0P")
        types["Tp0P"] = "flt "
        let selected = SensorKeySelection.dynamicTemperatureKeys(enumerated: keys) { types[$0] }
        XCTAssertEqual(selected, ["Tp0P"])
    }

    func testHistoryJunctionBelongsToRawWindowOnly() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let rawStart = HistoryQueryBounds.rawWindowStart(now: now, rawRetention: 24 * 60 * 60)
        XCTAssertFalse(HistoryQueryBounds.tierIncludes(bucket: rawStart, rawWindowStart: rawStart))
        XCTAssertTrue(HistoryQueryBounds.rawIncludes(timestamp: rawStart, rangeStart: now.addingTimeInterval(-7 * 24 * 60 * 60), rawWindowStart: rawStart))
        XCTAssertTrue(HistoryQueryBounds.tierIncludes(bucket: rawStart.addingTimeInterval(-60), rawWindowStart: rawStart))
    }

    func testFahrenheitDeltaDoesNotAddThirtyTwo() {
        XCTAssertEqual(TemperatureUnit.fahrenheit.convertDelta(10), 18, accuracy: 0.001)
        XCTAssertEqual(TemperatureUnit.fahrenheit.deltaWithUnit(10), "18°F")
        XCTAssertEqual(TemperatureUnit.fahrenheit.degreesWithUnit(10), "50°F")
    }

    func testDesignCapacityFallsBackToBatteryData() {
        XCTAssertEqual(BatteryTelemetryRules.designCapacity(topLevel: 6_000, nestedBatteryData: 5_000), 6_000)
        XCTAssertEqual(BatteryTelemetryRules.designCapacity(topLevel: nil, nestedBatteryData: 5_100), 5_100)
        XCTAssertNil(BatteryTelemetryRules.measuredCycleCount(nil))
        XCTAssertEqual(BatteryTelemetryRules.measuredCycleCount(42), 42)
    }

    func testMemoryUsedSubtractsPurgeableFromInternal() {
        let used = MemoryUsage.usedBytes(
            internalPages: 100,
            purgeablePages: 20,
            wiredPages: 10,
            compressorPages: 5,
            pageSize: 16_384
        )
        XCTAssertEqual(used, (80 + 10 + 5) * 16_384)
    }

    func testNetworkCountsOnlyPhysicalInterfaces() {
        XCTAssertTrue(NetworkInterfaceFilter.isPhysical("en0"))
        XCTAssertTrue(NetworkInterfaceFilter.isPhysical("en1"))
        XCTAssertFalse(NetworkInterfaceFilter.isPhysical("lo0"))
        XCTAssertFalse(NetworkInterfaceFilter.isPhysical("utun0"))
        XCTAssertFalse(NetworkInterfaceFilter.isPhysical("awdl0"))
        XCTAssertFalse(NetworkInterfaceFilter.isPhysical("bridge0"))
    }

    func testChartPositionsFollowTimeNotIndex() {
        let start = Date(timeIntervalSince1970: 0)
        let positions = ChartTimebase.xPositions(
            timestamps: [start, start.addingTimeInterval(10), start.addingTimeInterval(40)],
            plotMinX: 0,
            plotWidth: 100
        )
        XCTAssertEqual(positions[0], 0, accuracy: 0.001)
        XCTAssertEqual(positions[1], 25, accuracy: 0.001)
        XCTAssertEqual(positions[2], 100, accuracy: 0.001)
    }

    func testInstallerPassesReplaceFlagWhenAsked() {
        XCTAssertEqual(InstallerCommand.arguments(replacingCompetingController: true), ["--replace-macs-fan-control"])
        XCTAssertEqual(InstallerCommand.arguments(replacingCompetingController: false), [])
    }

    func testAlertGapResetsSustainClock() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(AlertSamplePolicy.shouldResetSustain(previous: start, current: start.addingTimeInterval(15)))
        XCTAssertTrue(AlertSamplePolicy.shouldResetSustain(previous: start, current: start.addingTimeInterval(120)))
    }

    func testMacModelCatalogIncludesM4AndLater() {
        XCTAssertTrue(MacModelCatalog.friendlyName(model: "Mac16,6", cpuBrand: "Apple M4 Pro").contains("MacBook Pro 14"))
        XCTAssertTrue(MacModelCatalog.friendlyName(model: "Mac16,12", cpuBrand: "Apple M4").contains("MacBook Air 13"))
        XCTAssertTrue(MacModelCatalog.friendlyName(model: "Mac17,2", cpuBrand: "Apple M5").contains("MacBook Pro 14"))
        XCTAssertEqual(MacModelCatalog.friendlyName(model: "Mac99,1", cpuBrand: "Apple M9"), "Mac99,1 (M9)")
    }
}
