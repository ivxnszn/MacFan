import XCTest
@testable import MacFan

@MainActor
final class ReliabilityRegressionTests: XCTestCase {
    /// The regression behind this: with keep-cool on, a launch or a wake on a
    /// cool Mac started the hardware check and spun every fan to maximum.
    func testKeepCoolOnAnUnverifiedCoolMacLeavesTheFansAlone() async {
        let fixture = makeFixture()
        let backend = MutableCapabilityBackend(capability: .firmwareLimited)
        let store = HistoryStore(inMemory: true)
        let model = AppModel(telemetry: fixture.telemetry, historyStore: store, controls: backend)

        await model.refresh()
        await waitUntil(model) { $0.capability == .firmwareLimited }
        model.engageComfortCooling()
        XCTAssertTrue(model.keepCoolAtLaunch)
        await fixture.telemetry.update(temperature: 79, timestamp: fixture.timestamp.addingTimeInterval(10))
        await model.refresh()
        model.handleSleep()
        await waitUntil(model) { $0.pendingMode == nil }
        await fixture.telemetry.update(temperature: 48, timestamp: fixture.timestamp.addingTimeInterval(20))
        model.handleWake()
        try? await Task.sleep(nanoseconds: 120_000_000)

        let applies = await backend.applyCount()
        XCTAssertEqual(applies, 0, "Nothing may reach the fans before the Mac is hot")
        XCTAssertEqual(model.activeMode, .system)
        XCTAssertTrue(model.keepCoolAtLaunch, "The preference itself must survive")
        await store.close()
    }

    func testKeepCoolStepsInOnceAnUnverifiedMacIsHot() async {
        let fixture = makeFixture()
        let backend = MutableCapabilityBackend(capability: .firmwareLimited)
        let store = HistoryStore(inMemory: true)
        let model = AppModel(telemetry: fixture.telemetry, historyStore: store, controls: backend)

        await model.refresh()
        await waitUntil(model) { $0.capability == .firmwareLimited }
        model.engageComfortCooling()
        await fixture.telemetry.update(temperature: 83, timestamp: fixture.timestamp.addingTimeInterval(10))
        await model.refresh()
        await waitUntil(model) { $0.smartBoostStatus == .boosting }
        XCTAssertEqual(model.activeMode, .smartBoost)
        XCTAssertEqual(model.smartBoostStatus, .boosting)
        await model.restoreSystem(silent: true)
        await store.close()
    }

    func testKeepCoolRearmsAfterSleepUnlessOwnerChoseAuto() async {
        let fixture = makeFixture()
        let backend = MutableCapabilityBackend(capability: .ready)
        let store = HistoryStore(inMemory: true)
        let model = AppModel(telemetry: fixture.telemetry, historyStore: store, controls: backend)

        await model.refresh()
        await waitUntil(model) { $0.capability == .ready }
        model.engageComfortCooling()
        await waitUntil(model) { $0.activeMode == .smartBoost }

        model.handleSleep()
        await waitUntil(model) { $0.activeMode == .system }
        await fixture.telemetry.update(temperature: 61, timestamp: fixture.timestamp.addingTimeInterval(30))
        model.handleWake()
        await waitUntil(model) { $0.activeMode == .smartBoost }
        XCTAssertEqual(model.activeMode, .smartBoost)

        model.activate(.system)
        await waitUntil(model) { $0.activeMode == .system }
        XCTAssertEqual(model.activeMode, .system)
        model.handleSleep()
        await fixture.telemetry.update(temperature: 62, timestamp: fixture.timestamp.addingTimeInterval(60))
        model.handleWake()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(model.activeMode, .system, "A manual Auto choice must stick across wake")
        await store.close()
    }

    func testStoppingCoolBurstDoesNotSuppressKeepCool() async {
        let fixture = makeFixture()
        let backend = MutableCapabilityBackend(capability: .ready)
        let store = HistoryStore(inMemory: true)
        let model = AppModel(telemetry: fixture.telemetry, historyStore: store, controls: backend)

        await model.refresh()
        await waitUntil(model) { $0.capability == .ready }
        model.engageComfortCooling()
        await waitUntil(model) { $0.activeMode == .smartBoost }
        model.startCoolBurst()
        await waitUntil(model) { $0.activeMode == .max }
        model.stopCoolBurst()
        await waitUntil(model) { $0.activeMode == .smartBoost }
        XCTAssertEqual(model.activeMode, .smartBoost)
        XCTAssertTrue(model.keepCoolAtLaunch)
        await store.close()
    }

    func testFailedKeepCoolWaitsBeforeRetrying() async {
        let fixture = makeFixture(temperature: 84)
        let backend = FailingSmartBoostBackend()
        let store = HistoryStore(inMemory: true)
        let model = AppModel(
            telemetry: fixture.telemetry,
            historyStore: store,
            controls: backend,
            comfortCoolingRetryInterval: 0.2
        )

        await model.refresh()
        await waitUntil(model) { $0.capability == .firmwareLimited }
        model.engageComfortCooling()
        await waitUntil(model) { $0.activeMode == .system && $0.pendingMode == nil }
        let firstAttempts = await backend.applyCount()
        XCTAssertEqual(firstAttempts, 1)
        await model.refresh()
        try? await Task.sleep(nanoseconds: 40_000_000)
        let duringBackoff = await backend.applyCount()
        XCTAssertEqual(duringBackoff, 1, "A failed keep-cool attempt must not retry on the next poll")
        try? await Task.sleep(nanoseconds: 250_000_000)
        await model.refresh()
        for _ in 0..<40 {
            if await backend.applyCount() > 1 { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let afterBackoff = await backend.applyCount()
        XCTAssertGreaterThan(afterBackoff, 1)
        await store.close()
    }

    func testWeekHistoryDoesNotEmitTheTwentyFourHourJunctionTwice() async {
        let store = HistoryStore(inMemory: true)
        // Place "now" 30 minutes into an hour so the 24 h cutoff splits one
        // week-view hour bucket between rolled-up history and still-raw samples.
        let now = Date(timeIntervalSince1970: 1_800_001_800)
        let cutoff = now.addingTimeInterval(-24 * 60 * 60)
        let hourStart = Date(timeIntervalSince1970: floor(cutoff.timeIntervalSince1970 / 3_600) * 3_600)
        await store.record(sample(at: hourStart.addingTimeInterval(60), temperature: 44))
        await store.record(sample(at: cutoff.addingTimeInterval(60), temperature: 57))
        await store.record(sample(at: now, temperature: 60))

        let week = await store.samples(for: .week, now: now)
        let stamps = week.map(\.timestamp.timeIntervalSince1970)
        XCTAssertEqual(stamps.count, Set(stamps).count, "The 24 h junction bucket must appear once")
        await store.close()
    }

    func testWeekHistoryKeepsRawSamplesBetweenRollupCutoffAndTwentyFourHours() async {
        let store = HistoryStore(inMemory: true)
        // now-24h is 50 s past a 300 s boundary, so rollup stops at the earlier
        // aligned cutoff and leaves a short raw remainder that week queries
        // must still return.
        let now = Date(timeIntervalSince1970: 1_800_001_850)
        let rawCutoff = now.addingTimeInterval(-24 * 60 * 60).timeIntervalSince1970
        let completedCutoff = floor(rawCutoff / 300) * 300
        let remainder = Date(timeIntervalSince1970: completedCutoff + 20)
        await store.record(sample(at: remainder, temperature: 73))
        await store.record(sample(at: now, temperature: 60))

        let week = await store.samples(for: .week, now: now)
        XCTAssertTrue(
            week.contains { abs(($0.maxCPUCelsius ?? $0.cpuCelsius ?? 0) - 73) < 0.001 },
            "A still-raw sample after the rollup cutoff must remain visible"
        )
        await store.close()
    }

    func testWeekHistoryKeepsRawSamplesThatAgedPastTheCutoffBeforeTheNextRollup() async {
        let store = HistoryStore(inMemory: true)
        let recordedAt = Date(timeIntervalSince1970: 1_800_001_850)
        let rawCutoff = recordedAt.addingTimeInterval(-24 * 60 * 60).timeIntervalSince1970
        let completedCutoff = floor(rawCutoff / 300) * 300
        let aging = Date(timeIntervalSince1970: completedCutoff + 20)
        await store.record(sample(at: aging, temperature: 71))
        await store.record(sample(at: recordedAt, temperature: 60))

        let later = recordedAt.addingTimeInterval(400)
        let week = await store.samples(for: .week, now: later)
        XCTAssertTrue(
            week.contains { abs(($0.maxCPUCelsius ?? $0.cpuCelsius ?? 0) - 71) < 0.001 },
            "A raw sample that aged past the 24 h cutoff must stay visible until rollup runs"
        )
        await store.close()
    }

    private func sample(at timestamp: Date, temperature: Double) -> TelemetrySample {
        TelemetrySample(
            timestamp: timestamp,
            hottestCelsius: temperature,
            cpuCelsius: temperature,
            gpuCelsius: nil,
            averageActualRPM: 2_000,
            averageFirmwareTargetRPM: nil,
            averageMacFanTargetRPM: nil,
            mode: .system,
            capability: .monitoring
        )
    }

    private func makeFixture(temperature: Double = 60) -> (telemetry: MutableRegressionTelemetry, timestamp: Date) {
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        return (MutableRegressionTelemetry(snapshot: regressionSnapshot(temperature: temperature, timestamp: timestamp)), timestamp)
    }

    private func waitUntil(_ model: AppModel, predicate: (AppModel) -> Bool) async {
        for _ in 0..<120 where !predicate(model) {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

private actor FailingSmartBoostBackend: FanControlBackend {
    private var applies = 0

    func capability() async -> ControlCapability { .firmwareLimited }

    func apply(mode: FanMode, fans: [FanReading], targets: [Int: Double]) async -> ControlResult {
        applies += 1
        return .unavailable(.firmwareLimited, "Firmware declined the request")
    }

    func restoreSystem() async -> ControlResult { .accepted([:]) }

    func applyCount() -> Int { applies }
}

private actor MutableCapabilityBackend: FanControlBackend {
    private var capabilityValue: ControlCapability
    private var applies = 0

    init(capability: ControlCapability) {
        capabilityValue = capability
    }

    func setCapability(_ capability: ControlCapability) {
        capabilityValue = capability
    }

    func capability() async -> ControlCapability { capabilityValue }

    func applyCount() -> Int { applies }

    func apply(mode: FanMode, fans: [FanReading], targets: [Int: Double]) async -> ControlResult {
        applies += 1
        if !capabilityValue.canControl, mode != .system {
            // Explicit control is allowed to prove the hardware even when the
            // last poll still reported firmwareLimited.
            capabilityValue = .ready
        }
        guard capabilityValue.canControl else {
            return .unavailable(capabilityValue, capabilityValue.detail)
        }
        switch mode {
        case .max:
            return .accepted(Dictionary(uniqueKeysWithValues: fans.map { ($0.id, $0.maximumRPM) }))
        case .expert:
            return .accepted(targets)
        case .system, .smartBoost:
            return .accepted([:])
        }
    }

    func restoreSystem() async -> ControlResult { .accepted([:]) }
}

private actor MutableRegressionTelemetry: ThermalTelemetryProviding {
    private var current: ThermalSnapshot

    init(snapshot: ThermalSnapshot) {
        current = snapshot
    }

    func snapshot() async -> ThermalSnapshot { current }
    func resetAfterWake() async {}

    func update(temperature: Double, timestamp: Date) {
        current = regressionSnapshot(temperature: temperature, timestamp: timestamp)
    }
}

private func regressionSnapshot(temperature: Double, timestamp: Date) -> ThermalSnapshot {
    let cpu = SensorReading(key: "TC0P", name: "CPU thermal", celsius: temperature)
    return ThermalSnapshot(
        timestamp: timestamp,
        hottest: cpu,
        cpu: cpu,
        gpu: nil,
        fans: [
            FanReading(id: 0, name: "Left fan", actualRPM: 3_000, minimumRPM: 2_000, maximumRPM: 6_800, firmwareTargetRPM: nil)
        ],
        sensors: [cpu],
        sourceStatus: "Deterministic unit test"
    )
}
