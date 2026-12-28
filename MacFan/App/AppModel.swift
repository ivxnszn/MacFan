import Accessibility
import Foundation
import Observation

/// UI surfaces that report visibility so the sampler can slow down when
/// nobody is looking and speed up the moment something opens.
enum VisibleSurface: Hashable, Sendable {
    case popover
    case dashboard
}

/// Owns the live state and every task that changes it.
///
/// `Observable` without the macro: the values it offers belong to the three
/// live states below, which do the tracking. Reading one through the model is
/// the same as reading it from its owner.
@MainActor
final class AppModel: Observable {
    let thermal = ThermalLiveState()
    let control = ControlLiveState()
    let coder = CoderLiveState()

    var snapshot: ThermalSnapshot {
        get { thermal.snapshot }
        set { thermal.snapshot = newValue }
    }
    var capability: ControlCapability {
        get { control.capability }
        set { control.capability = newValue }
    }

    var activeMode: FanMode {
        get { control.activeMode }
        set { control.activeMode = newValue }
    }
    var history: [TelemetrySample] {
        get { thermal.history }
        set { thermal.history = newValue }
    }
    var thermalTrail: [TelemetrySample] {
        get { thermal.thermalTrail }
        set { thermal.thermalTrail = newValue }
    }
    var selectedRange: HistoryRange {
        get { thermal.selectedRange }
        set { thermal.selectedRange = newValue }
    }
    var smartBoostPolicy: SmartBoostPolicy {
        get { control.smartBoostPolicy }
        set { control.smartBoostPolicy = newValue }
    }
    var smartBoostStatus: SmartBoostStatus {
        get { control.smartBoostStatus }
        set { control.smartBoostStatus = newValue }
    }
    var isExpertUnlocked: Bool {
        get { control.isExpertUnlocked }
        set { control.isExpertUnlocked = newValue }
    }
    var expertRPM: [Int: Double] {
        get { control.expertRPM }
        set { control.expertRPM = newValue }
    }
    var expertCurves: [Int: FanCurve] {
        get { control.expertCurves }
        set { control.expertCurves = newValue }
    }
    var expertUsesCurve: Bool {
        get { control.expertUsesCurve }
        set { control.expertUsesCurve = newValue }
    }
    var toast: String? {
        get { control.toast }
        set { control.toast = newValue }
    }
    /// Latest measured CPU temperature, including readings the UI treats as
    /// visually unchanged. Heat alerts must follow this value, not the gated snapshot.
    var measuredCPUCelsius: Double? {
        get { thermal.measuredCPUCelsius }
        set { thermal.measuredCPUCelsius = newValue }
    }
    /// Non-nil while a mode request is in flight so the UI can show progress.
    /// Verified hardware writes are legitimately slow (the M-series firmware
    /// unlock alone can take ~10 seconds); the interface must say so.
    var pendingMode: FanMode? {
        get { control.pendingMode }
        set { control.pendingMode = newValue }
    }
    var coolBurstUntil: Date? {
        get { control.coolBurstUntil }
        set { control.coolBurstUntil = newValue }
    }
    /// "Keep cool" preference: when set, MacFan re-arms comfort cooling
    /// automatically once hardware control is available after launch. Persisted
    /// so the machine stays cool across restarts without the owner re-enabling
    /// it. The failsafe is unchanged — this only re-issues the ordinary,
    /// preflighted Smart Boost activation.
    var keepCoolAtLaunch: Bool {
        get { control.keepCoolAtLaunch }
        set { control.keepCoolAtLaunch = newValue }
    }
    private static let keepCoolDefaultsKey = "macfan.keepCoolAtLaunch"
    private static let policyDefaultsKey = "macfan.smartPolicy"
    private static let curvesDefaultsKey = "macfan.manualCurves"
    /// Manual Auto suppresses keep-cool until the owner turns it on again.
    /// Sleep, wake, and a delayed helper becoming ready do not count as Auto.
    private var comfortCoolingSuppressedByManualAuto: Bool {
        get { control.keepCoolIsPaused }
        set { if control.keepCoolIsPaused != newValue { control.keepCoolIsPaused = newValue } }
    }
    /// A failed Smart Boost attempt must not re-arm on every capability poll
    /// while the helper is still firmware-limited. A later ready state, or the
    /// owner turning keep-cool on again, clears the block.
    private var comfortCoolingRetryAfter: Date?
    private let comfortCoolingRetryInterval: TimeInterval
    /// Incremented on every telemetry sample so alerts are not tied to UI redraws.
    var measurementSerial: UInt {
        get { thermal.measurementSerial }
        set { thermal.measurementSerial = newValue }
    }
    /// Window visibility, including minimization and full occlusion. Views with
    /// their own expensive samplers can use this to pause without throwing
    /// away transient dashboard state.
    var isDashboardVisible: Bool {
        get { thermal.isDashboardVisible }
        set { thermal.isDashboardVisible = newValue }
    }

    /// Session sensor statistics belong to the app process, not to a window.
    /// Keeping this model here preserves min/average/max and trails when the
    /// dashboard is closed, while avoiding any subscription from AppModel to
    /// its high-frequency publications.
    let sensorSession = SensorSessionModel()
    let throttleJournal: ThrottleJournal
    let buildReplay = BuildReplayDetector()
    var projectEnergy: [ProjectEnergyGroup] {
        get { coder.projectEnergy }
        set { coder.projectEnergy = newValue }
    }
    var listeningPorts: [ListeningPort] {
        get { coder.listeningPorts }
        set { coder.listeningPorts = newValue }
    }
    var systemWatts: Double? {
        get { coder.systemWatts }
        set { coder.systemWatts = newValue }
    }
    /// Changes when the history was cleared, so pages that hold a part of it
    /// read it again.
    private(set) var historyGeneration: UInt {
        get { thermal.historyGeneration }
        set { thermal.historyGeneration = newValue }
    }
    private var lastCoderSample = Date.distantPast
    private var coderSampleInFlight = false
    private var energyDelta = EnergyDelta()
    private var lastStatusWrite = Date.distantPast
    private var hasSavedProfile = false
    private var thermalObserver: NSObjectProtocol?

    private let telemetry: any ThermalTelemetryProviding
    private let historyStore: HistoryStore
    private let controls: any FanControlBackend
    private let usesTestFixture: Bool
    private let uiTestScenario: UITestScenario?
    private let coolBurstDuration: TimeInterval
    private var samplerTask: Task<Void, Never>?
    private var samplerSleepTask: Task<Void, Never>?
    private var samplerSleepToken: UInt = 0
    private var vitalsTask: Task<Void, Never>?
    private var momentRecorder = MomentRecorder()
    private var toastTask: Task<Void, Never>?
    private var visibleSurfaces: Set<VisibleSurface> = []
    private var smartBoost = SmartBoostEngine()
    private var lastDashboardHistoryRefresh = Date.distantPast
    private var lastTrailRefresh = Date.distantPast
    private var lastCapabilityRefresh = Date.distantPast
    private var verifiedMacFanTargets: [Int: Double] {
        get { control.appliedTargets }
        set { if control.appliedTargets != newValue { control.appliedTargets = newValue } }
    }
    private let usesLiveTelemetry: Bool
    private var capabilityRefreshTask: Task<Void, Never>?
    private var capabilityRefreshToken: UInt = 0
    private var periodicControlRuleTask: Task<Void, Never>?
    private var periodicControlRuleToken: UInt = 0
    private var periodicControlRuleNeedsRefresh = false
    private var modeRequestTask: Task<Void, Never>?
    private var coolBurstExpiryTask: Task<Void, Never>?
    private var historyWriteTask: Task<Void, Never>?
    private var dashboardHistoryReloadTask: Task<Void, Never>?
    private var trailReloadTask: Task<Void, Never>?
    private var dashboardHistoryRequestToken: UInt = 0
    private var trailRequestToken: UInt = 0
    /// Invalidates late UI results when a newer control intent supersedes an
    /// in-flight request. The backend serializes hardware commands, so an
    /// emergency System request queues immediately after the active write and
    /// becomes the final command seen by the helper.
    private var controlRequestGeneration: UInt = 0
    /// A speed was chosen while another request was on its way.
    private var manualSpeedIsWaiting = false

    // Delta tracking for record (only persist when meaningful change)
    private var lastRecordedTemp: Double?
    private var lastRecordedRPM: Double?
    private var lastRecordTime = Date.distantPast
    private var lastTelemetryTimestamp = Date.distantPast

    private var curveTemperature = CurveTemperature()
    private var manualHeatGuard = ManualHeatGuard()
    /// What the owner last sent. A handle that is still being dragged is not
    /// part of it.
    private var sentManual: (rpm: [Int: Double], curves: [Int: FanCurve]) = ([:], [:])
    private var manualConfirmedAt = Date.distantPast

    convenience init() {
        // The XCTest host must never start a hardware sampler or contact the installed helper.
        let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if let scenario = UITestScenario.current ?? (isTestHost ? .named("idle") : nil) {
            self.init(
                telemetry: FixtureTelemetryService(scenario: scenario),
                historyStore: HistoryStore(inMemory: true),
                controls: FixtureControlBackend(state: scenario.capability),
                usesTestFixture: true,
                uiTestScenario: scenario
            )
        } else {
            self.init(
                telemetry: AppleSMCTelemetryService(),
                historyStore: HistoryStore(),
                controls: LocalHelperControlBackend(),
                usesTestFixture: false
            )
        }
    }

    /// Internal dependency injection keeps control failure paths deterministic
    /// in tests and guarantees UI fixtures never contact a live root helper.
    init(
        telemetry: any ThermalTelemetryProviding,
        historyStore: HistoryStore,
        controls: any FanControlBackend,
        usesTestFixture: Bool = false,
        uiTestScenario: UITestScenario? = nil,
        coolBurstDuration: TimeInterval = 10 * 60,
        comfortCoolingRetryInterval: TimeInterval = 30
    ) {
        self.telemetry = telemetry
        self.historyStore = historyStore
        self.controls = controls
        self.usesTestFixture = usesTestFixture
        self.uiTestScenario = uiTestScenario
        let live = telemetry is AppleSMCTelemetryService && !usesTestFixture
        self.usesLiveTelemetry = live
        self.throttleJournal = ThrottleJournal(fileURL: live ? ThrottleJournal.defaultURL : nil)
        control.isExpertUnlocked = uiTestScenario?.unlocksManual == true
        self.coolBurstDuration = coolBurstDuration.isFinite && coolBurstDuration >= 0
            ? coolBurstDuration
            : 10 * 60
        self.comfortCoolingRetryInterval = comfortCoolingRetryInterval.isFinite && comfortCoolingRetryInterval >= 0
            ? comfortCoolingRetryInterval
            : 30
        thermal.onRangeChange = { [weak self] in
            self?.requestDashboardHistoryReload(force: true)
        }
        control.onPolicyChange = { [weak self] in
            guard let self else { return }
            self.smartBoost.updatePolicy(self.smartBoostPolicy)
            // The value shown by the slider and chart must also be the value
            // driving an already-armed Smart mode. Coalescing keeps slider
            // edits from building a helper-command backlog.
            if self.activeMode == .smartBoost {
                self.schedulePeriodicControlRuleIfNeeded()
            }
            if self.usesLiveTelemetry, let data = try? JSONEncoder().encode(self.smartBoostPolicy) {
                UserDefaults.standard.set(data, forKey: Self.policyDefaultsKey)
            }
        }
        control.onCurvesChange = { [weak self] curves in
            // A fan that is not read right now keeps the curve it had.
            guard let self, self.usesLiveTelemetry, let data = try? JSONEncoder().encode(self.keptCurves.merging(curves) { $1 }) else { return }
            UserDefaults.standard.set(data, forKey: Self.curvesDefaultsKey)
        }
        control.onKeepCoolChange = { [weak self] enabled in
            guard let self, self.usesLiveTelemetry else { return }
            UserDefaults.standard.set(enabled, forKey: Self.keepCoolDefaultsKey)
        }
        // Only the production live-telemetry model may read the user's
        // persisted comfort preference. Dependency-injected models (including
        // tests and previews) must start from a neutral state; otherwise a
        // real preference can silently arm Smart Boost in a fixture and make
        // manual fan-control tests appear nondeterministic.
        if usesLiveTelemetry {
            let defaults = UserDefaults.standard
            keepCoolAtLaunch = defaults.bool(forKey: Self.keepCoolDefaultsKey)
            if let policy = defaults.data(forKey: Self.policyDefaultsKey).flatMap({ try? JSONDecoder().decode(SmartBoostPolicy.self, from: $0) }),
               policy.validates() {
                smartBoostPolicy = policy
            } else if keepCoolAtLaunch {
                // Before the threshold was kept, starting with the Mac meant 80 degrees.
                smartBoostPolicy = .comfort
            }
        }
        buildReplay.onFinish = { [weak self] build in
            guard let self, self.usesLiveTelemetry else { return }
            self.enqueueHistoryWrite { await $0.record(build) }
        }
    }

    deinit {
        samplerTask?.cancel()
        samplerSleepTask?.cancel()
        capabilityRefreshTask?.cancel()
        periodicControlRuleTask?.cancel()
        modeRequestTask?.cancel()
        coolBurstExpiryTask?.cancel()
        dashboardHistoryReloadTask?.cancel()
        trailReloadTask?.cancel()
        toastTask?.cancel()
        vitalsTask?.cancel()
    }

    func start() {
        guard samplerTask == nil else { return }
        observeThermalPressure()
        samplerTask = Task { [weak self] in
            if self?.usesTestFixture == true {
                await self?.seedTestHistory()
                self?.requestVisibleHistoryReloads(force: true)
            } else {
                await self?.restoreBuilds()
            }
            while !Task.isCancelled {
                await self?.refresh()
                guard !Task.isCancelled else { return }
                guard let sleep = self?.beginSamplerSleep(seconds: self?.samplerInterval ?? 15) else { return }
                await sleep.task.value
                self?.finishSamplerSleep(token: sleep.token)
            }
        }
    }

    private func observeThermalPressure() {
        guard thermalObserver == nil else { return }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.thermalPressureChanged() }
        }
    }

    /// The colour of every surface follows macOS at once, not at the next reading.
    private func thermalPressureChanged() {
        guard !usesTestFixture else { return }
        let raw = ProcessInfo.processInfo.thermalState.rawValue
        throttleJournal.observe(thermalStateRaw: raw)
        thermal.updateMood(thermalStateRaw: raw)
    }

    func stop() {
        throttleJournal.closeOpenEpisode()
        let context = prepareForStop()
        modeRequestTask = Task { [weak self] in
            await self?.performSystemRestore(context)
        }
    }

    /// Used by application termination so macOS does not tear down the XPC
    /// connection until the final System restore has replied (or timed out).
    func stopAndRestore() async {
        throttleJournal.closeOpenEpisode()
        let context = prepareForStop()
        await performSystemRestore(context)
    }

    private func prepareForStop() -> SystemRestoreContext {
        samplerTask?.cancel()
        samplerTask = nil
        wakeSampler()
        capabilityRefreshTask?.cancel()
        capabilityRefreshToken &+= 1
        capabilityRefreshTask = nil
        dashboardHistoryRequestToken &+= 1
        trailRequestToken &+= 1
        dashboardHistoryReloadTask?.cancel()
        dashboardHistoryReloadTask = nil
        trailReloadTask?.cancel()
        trailReloadTask = nil

        // A quit request supersedes every pending/rule write. The helper
        // serializes commands, so this restore queues behind any already-entered
        // write and is the final hardware command even if cancellation cannot
        // interrupt that XPC request.
        return beginSystemRestore(silent: true, forceHardware: true)
    }

    /// Adaptive cadence: fast only while someone is actually looking. Active
    /// control modes keep their 3-second responsiveness floor regardless of
    /// visibility — the helper's independent 12-second heartbeat lease and all
    /// failsafe behavior are untouched by this policy.
    var samplerInterval: TimeInterval {
        if activeMode != .system { return 3 }
        if visibleSurfaces.contains(.popover) { return 2 }
        // Long-form charts do not benefit from menu-bar-speed polling. Five
        // seconds keeps them feeling live while reducing the chance that a
        // telemetry/database refresh lands in the middle of a scroll gesture.
        if visibleSurfaces.contains(.dashboard) { return 5 }
        return 15
    }

    func surfaceDidShow(_ surface: VisibleSurface) {
        setSurface(surface, visible: true)
    }

    func surfaceDidHide(_ surface: VisibleSurface) {
        setSurface(surface, visible: false)
    }

    /// Idempotent because a dashboard window can report both delegate and
    /// occlusion notifications for the same transition.
    func setSurface(_ surface: VisibleSurface, visible: Bool) {
        let changed: Bool
        if visible {
            changed = visibleSurfaces.insert(surface).inserted
        } else {
            changed = visibleSurfaces.remove(surface) != nil
        }

        if surface == .dashboard, isDashboardVisible != visible {
            isDashboardVisible = visible
        }
        guard changed else { return }

        if visible {
            wakeSampler()
            // Both surfaces draw the last 90 minutes.
            requestTrailReload(force: true)
            if surface == .dashboard { requestDashboardHistoryReload(force: true) }
        } else {
            if surface == .dashboard {
                dashboardHistoryRequestToken &+= 1
                dashboardHistoryReloadTask?.cancel()
                dashboardHistoryReloadTask = nil
            }
            if visibleSurfaces.isEmpty {
                trailRequestToken &+= 1
                trailReloadTask?.cancel()
                trailReloadTask = nil
            }
        }
    }

    private func wakeSampler() {
        samplerSleepTask?.cancel()
        samplerSleepTask = nil
    }

    /// A stored cancellable sleep has a single owner and cannot accidentally
    /// resume a later loop iteration (the continuation implementation could).
    /// Its closure captures no model, avoiding a sleep-duration retain cycle.
    private func beginSamplerSleep(seconds: TimeInterval) -> (token: UInt, task: Task<Void, Never>) {
        samplerSleepTask?.cancel()
        samplerSleepToken &+= 1
        let token = samplerSleepToken
        let task = Task<Void, Never> {
            try? await Task.sleep(for: .seconds(max(0, seconds)))
        }
        samplerSleepTask = task
        return (token, task)
    }

    private func finishSamplerSleep(token: UInt) {
        guard token == samplerSleepToken else { return }
        samplerSleepTask = nil
    }

    func refresh() async {
        let nextSnapshot = await telemetry.snapshot()
        guard !Task.isCancelled, nextSnapshot.timestamp >= lastTelemetryTimestamp else { return }
        lastTelemetryTimestamp = nextSnapshot.timestamp
        sensorSession.observe(nextSnapshot.sensors, at: nextSnapshot.timestamp)
        measurementSerial &+= 1
        measuredCPUCelsius = nextSnapshot.displayTemperature?.celsius
        readManualHeat(nextSnapshot)
        thermal.updateMood(thermalStateRaw: uiTestScenario?.thermalStateRaw ?? ProcessInfo.processInfo.thermalState.rawValue)
        if !snapshot.isVisuallyEquivalent(to: nextSnapshot) {
            snapshot = nextSnapshot
        }
        prepareManualSpeeds()
        // Everything below may involve a slow helper or SQLite. Schedule it
        // after publishing the live snapshot so the menu item and visible
        // temperature never wait behind a firmware preflight or chart query.
        scheduleCapabilityRefreshIfNeeded()
        schedulePeriodicControlRuleIfNeeded()
        enqueueHistoryRecord(for: nextSnapshot)
        requestVisibleHistoryReloads(force: false)
        refreshCoderDiagnostics(snapshot: nextSnapshot)
        recordVitals()
        MacFanIntentBridge.consumePending()
    }

    /// Keeps the last ten minutes of load. One reading costs less than the
    /// temperature it comes with, so it follows the same clock.
    private func recordVitals() {
        guard usesLiveTelemetry || uiTestScenario != nil, vitalsTask == nil else { return }
        vitalsTask = Task { [weak self] in
            let usage = await SystemUsageScheduler.shared.sample()
            guard let self, !Task.isCancelled else { return }
            vitalsTask = nil
            // The very first reading has nothing to compare the processor with.
            guard !usage.perCorePercent.isEmpty else { return }
            let vitals = VitalsTrail.Vitals(cpu: usage.cpuTotalPercent, gpu: usage.gpuPercent, memory: usage.memoryPercent, watts: systemWatts)
            if uiTestScenario != nil, thermal.vitalsTrail.columns.isEmpty {
                for column in 0..<VitalsTrail.count {
                    let share = 0.45 + 0.55 * Double(column) / Double(VitalsTrail.count) + 0.12 * sin(Double(column) * 0.7)
                    thermal.vitalsTrail.record(
                        .init(cpu: min(100, vitals.cpu * share), gpu: vitals.gpu.map { $0 * share }, memory: vitals.memory * (0.9 + share / 10), watts: vitals.watts.map { $0 * share }),
                        at: .now.addingTimeInterval(-Double(VitalsTrail.count - column) * VitalsTrail.step)
                    )
                }
            }
            thermal.vitalsTrail.record(vitals, at: .now)
            guard usesLiveTelemetry else { return }
            let finished = momentRecorder.observe(
                celsius: measuredCPUCelsius, fanRPM: snapshot.averageActualRPM, vitals: vitals, projects: projectEnergy, at: .now
            )
            if let finished { enqueueHistoryWrite { await $0.record(finished) } }
        }
    }

    private func restoreBuilds() async {
        guard usesLiveTelemetry else { return }
        buildReplay.restore(await builds(from: .now.addingTimeInterval(-HistoryRange.month.interval), to: .now))
    }

    /// Writes happen in the order they were asked for, whatever they write.
    private func enqueueHistoryWrite(_ write: @escaping @Sendable (HistoryStore) async -> Void) {
        let previousWrite = historyWriteTask
        let store = historyStore
        historyWriteTask = Task {
            await previousWrite?.value
            await write(store)
        }
    }

    // MARK: - The past

    /// The minute that explains a column of a chart: the hottest one in it.
    func hottestMoment(from start: Date, to end: Date) async -> Moment? {
        // A column can be shorter than a minute, so it starts with its minute.
        let minute = (start.timeIntervalSince1970 / MomentRecorder.length).rounded(.down) * MomentRecorder.length
        let written = await historyStore.hottestMoment(from: Date(timeIntervalSince1970: minute), to: end)
        // Minutes are written when they are over. The last one is still here.
        guard let current = momentRecorder.current, current.at < end, current.at.addingTimeInterval(MomentRecorder.length) > start else { return written }
        guard let written else { return current }
        return (current.celsius ?? -.infinity) > (written.celsius ?? -.infinity) ? current : written
    }

    func samples(from start: Date, to end: Date, bucket: Int) async -> [TelemetrySample] {
        await historyWriteTask?.value
        return await historyStore.samples(from: start, to: end, bucket: bucket)
    }

    func builds(from start: Date, to end: Date) async -> [BuildReplay] {
        await historyWriteTask?.value
        return await historyStore.builds(from: start, to: end)
    }

    func heatMap() async -> HeatMap {
        await historyWriteTask?.value
        return await historyStore.heatMap()
    }

    func terminateListeningPort(_ port: ListeningPort) {
        guard usesLiveTelemetry else { return }
        if CoderSampler.terminate(port: port) {
            listeningPorts.removeAll { $0.id == port.id }
            presentToast(LocalizedCopy.format("Stop signal sent to %@", port.processName))
        } else {
            presentToast(LocalizedCopy.text("MacFan did not stop that process"))
        }
    }

    /// Every sensor of this Mac, in English. One that nobody has named yet
    /// carries its own key as a name, ready to be replaced.
    func hardwareProfile() async -> MacHardwareProfile {
        let names = MacHardwareProfile.ofThisMac
        let fans = snapshot.fans.map(\.id)
        return MacHardwareProfile(
            schemaVersion: CoderDiagnostics.profileSchemaVersion,
            modelIdentifier: MacHardwareProfile.currentModel,
            sensors: await telemetry.temperatureKeys().map { .init(key: $0, name: names?.sensorName($0) ?? $0) },
            fans: fans.map { index in
                let usual = fans.count == 2 ? (index == 0 ? "Left fan" : "Right fan") : "Fan \(index + 1)"
                return .init(index: index, name: names?.fanName(index) ?? usual)
            }
        )
    }

    private func refreshCoderDiagnostics(snapshot: ThermalSnapshot) {
        if let scenario = uiTestScenario {
            throttleJournal.observe(thermalStateRaw: scenario.thermalStateRaw)
            scenario.populate(coder)
            scenario.replayBuilds(into: buildReplay)
            return
        }
        guard usesLiveTelemetry else { return }
        let thermalRaw = ProcessInfo.processInfo.thermalState.rawValue
        throttleJournal.observe(thermalStateRaw: thermalRaw)
        let now = Date()
        guard !coderSampleInFlight, now.timeIntervalSince(lastCoderSample) >= 5 else { return }
        lastCoderSample = now
        coderSampleInFlight = true
        Task.detached(priority: .utility) { [weak self, telemetry] in
            let sweep = CoderSampler.sweep()
            let watts = await telemetry.systemWatts()
            await self?.publishCoderDiagnostics(sweep, watts: watts, snapshot: snapshot, thermalStateRaw: thermalRaw)
        }
    }

    private func publishCoderDiagnostics(
        _ sweep: CoderSampler.Sweep,
        watts: Double?,
        snapshot: ThermalSnapshot,
        thermalStateRaw: Int
    ) {
        coderSampleInFlight = false
        let cpu = snapshot.displayTemperature?.celsius
        let (used, elapsed) = energyDelta.advance(sweep.processes, at: sweep.takenAt)
        let groups = ProjectEnergyGrouping.groups(from: used, elapsed: elapsed)
        if projectEnergy != groups { projectEnergy = groups }
        if listeningPorts != sweep.ports { listeningPorts = sweep.ports }
        if systemWatts != watts { systemWatts = watts }
        buildReplay.observe(
            samples: used,
            cpuCelsius: cpu,
            slowedSeconds: throttleJournal.observedSlowdownSeconds,
            at: sweep.takenAt
        )

        // The command line reads this file. Nobody needs a rewrite every few
        // seconds while MacFan is only sitting in the menu bar.
        let interval: TimeInterval = visibleSurfaces.isEmpty ? 25 : 5
        guard sweep.takenAt.timeIntervalSince(lastStatusWrite) >= interval else { return }
        lastStatusWrite = sweep.takenAt
        let report = MacFanCLIReport(
            schemaVersion: CoderDiagnostics.cliSchemaVersion,
            generatedAt: sweep.takenAt,
            cpuCelsius: cpu,
            fanRPM: snapshot.averageActualRPM,
            systemWatts: watts,
            thermalState: .init(raw: thermalStateRaw),
            throttledSecondsLast24h: throttleJournal.slowedSeconds,
            projects: groups,
            ports: sweep.ports,
            builds: buildReplay.visibleBuilds
        )
        Task.detached(priority: .utility) { MacFanStatusStore.save(report) }
        guard !hasSavedProfile else { return }
        hasSavedProfile = true
        Task(priority: .utility) { MacFanStatusStore.saveProfile(await hardwareProfile()) }
    }

    func activate(_ mode: FanMode) {
        // Returning control to macOS is the escape hatch. It must remain
        // available even while a slower verified Max/Manual write is pending.
        guard mode == .system || pendingMode == nil else { return }
        guard mode != .expert || isExpertUnlocked else {
            presentToast(LocalizedCopy.text("Manual is locked. Unlock it in the window."))
            return
        }
        // Intentionally do not guard on capability.canControl here for Max/Smart:
        // capabilityLocked() inside apply() will transparently attempt preflight
        // (subject to 30s throttle) and proceed if it succeeds. This fixes cases
        // where the last published capability is stale firmwareLimited but control
        // can now be obtained. Unavailable results still fail-safe with a toast.
        if mode == .system {
            if keepCoolAtLaunch {
                comfortCoolingSuppressedByManualAuto = true
            }
            queueSystemRestore(silent: false, forceHardware: false)
            return
        }

        // Choosing Smart again ends the pause that a press on Auto began.
        if mode == .smartBoost { comfortCoolingSuppressedByManualAuto = false }
        invalidateControlWork(cancelModeRequest: true)
        controlRequestGeneration &+= 1
        let generation = controlRequestGeneration
        pendingMode = mode
        modeRequestTask = Task { [weak self] in
            guard let self else { return }
            defer { finishModeRequest(generation) }
            // Auto may have superseded this request before Swift schedules the
            // task. Never let that stale request reach the hardware backend.
            guard generation == controlRequestGeneration, !Task.isCancelled else { return }
            if mode == .expert { sentManual = (expertRPM, expertCurves) }
            let targets = mode == .expert ? expertTargets() : [:]
            let fans = snapshot.fans
            guard generation == controlRequestGeneration, !Task.isCancelled else { return }
            let result = await controls.apply(mode: mode, fans: fans, targets: targets)
            guard generation == controlRequestGeneration, !Task.isCancelled else { return }
            switch result {
            case .accepted(let confirmedTargets):
                activeMode = mode
                verifiedMacFanTargets = confirmedTargets
                if mode == .expert { manualWasConfirmed(asked: targets) }
                // Immediately advertise ready control so UI and later polls do not
                // see a stale firmwareLimited and auto-restore (handing fans back to macOS).
                if capability != .ready { capability = .ready }
                if mode == .smartBoost {
                    smartBoost = SmartBoostEngine(policy: smartBoostPolicy)
                    smartBoostStatus = .armed
                    schedulePeriodicControlRuleIfNeeded()
                } else {
                    smartBoostStatus = .inactive
                }
                announce(LocalizedCopy.format("%@ is active", mode.uiTitle))
            case .unavailable(let newCapability, let message):
                await failSafeAfterControlFailure(
                    capability: newCapability,
                    message: message,
                    expectedGeneration: generation
                )
            }
        }
    }

    /// Starts Smart now and at every launch. If control is not available yet,
    /// it re-arms the moment preflight passes. The threshold stays the owner's.
    func engageComfortCooling() {
        keepCoolAtLaunch = true
        comfortCoolingSuppressedByManualAuto = false
        comfortCoolingRetryAfter = nil
        // Until the owner picks a threshold, starting with the Mac means 80 degrees.
        if smartBoostPolicy == SmartBoostPolicy() { smartBoostPolicy = .comfort }
        let trigger = TemperatureUnit.current.degreesWithUnit(smartBoostPolicy.triggerCelsius)
        if capability.canControl {
            activate(.smartBoost)
        } else if capability.canAttemptControl {
            // The hardware check runs the fans at maximum. On a cool Mac it
            // waits for the heat that would justify it.
            maybeArmComfortCoolingAfterLaunch()
            presentToast(LocalizedCopy.format("Smart is ready. It steps in at %@.", trigger))
        } else {
            presentToast(LocalizedCopy.text("Smart starts once fan control is ready."))
        }
    }

    /// Re-arm keep-cool from the persisted preference after launch, wake, or
    /// the helper becoming ready. A manual Auto choice is the only suppression.
    private func maybeArmComfortCoolingAfterLaunch() {
        guard ComfortCoolingPolicy.shouldRearm(
            preferenceEnabled: keepCoolAtLaunch,
            suppressedByManualAuto: comfortCoolingSuppressedByManualAuto,
            controlIsVerified: capability.canControl,
            controlCanBeAttempted: capability.canAttemptControl,
            cpuCelsius: measuredCPUCelsius,
            triggerCelsius: smartBoostPolicy.triggerCelsius,
            activeModeIsSystem: activeMode == .system,
            hasPendingMode: pendingMode != nil,
            retryAfter: comfortCoolingRetryAfter
        ) else { return }
        activate(.smartBoost)
    }

    func restoreSystem(silent: Bool = false) async {
        let context = beginSystemRestore(silent: silent, forceHardware: false)
        await performSystemRestore(context)
    }

    private struct SystemRestoreContext: Sendable {
        let generation: UInt
        let hadVerifiedControl: Bool
        let shouldAttemptHardwareRestore: Bool
        let silent: Bool
    }

    private func queueSystemRestore(silent: Bool, forceHardware: Bool) {
        let context = beginSystemRestore(silent: silent, forceHardware: forceHardware)
        modeRequestTask = Task { [weak self] in
            await self?.performSystemRestore(context)
        }
    }

    /// Update UI state synchronously before waiting on the helper. Auto is the
    /// escape hatch, and a stale rule is invalidated before it can enter the
    /// backend. The serialized restore then becomes the final hardware command.
    private func beginSystemRestore(
        silent: Bool,
        forceHardware: Bool,
        capabilityOverride: ControlCapability? = nil
    ) -> SystemRestoreContext {
        let hadVerifiedControl = capability.canControl
        let hadPotentialOverride = activeMode != .system
            || pendingMode.map { $0 != .system } == true
            || !verifiedMacFanTargets.isEmpty

        invalidateControlWork(cancelModeRequest: true)
        controlRequestGeneration &+= 1
        let generation = controlRequestGeneration
        pendingMode = .system
        activeMode = .system
        coolBurstUntil = nil
        smartBoost.reset()
        smartBoostStatus = .inactive
        verifiedMacFanTargets = [:]
        if let capabilityOverride, capability != capabilityOverride {
            capability = capabilityOverride
        }
        return SystemRestoreContext(
            generation: generation,
            hadVerifiedControl: hadVerifiedControl,
            shouldAttemptHardwareRestore: forceHardware || hadVerifiedControl || hadPotentialOverride,
            silent: silent
        )
    }

    private func performSystemRestore(_ context: SystemRestoreContext) async {
        guard context.generation == controlRequestGeneration else { return }
        let restoreResult = context.shouldAttemptHardwareRestore ? await controls.restoreSystem() : nil
        guard context.generation == controlRequestGeneration else { return }

        var restoreFailureMessage: String?
        if case .unavailable(let nextCapability, let message)? = restoreResult {
            if capability != nextCapability { capability = nextCapability }
            restoreFailureMessage = message
        }
        pendingMode = nil
        modeRequestTask = nil
        if !context.silent {
            if case .accepted? = restoreResult {
                announce(LocalizedCopy.text("MacFan released fan control to macOS"))
            } else if let restoreFailureMessage {
                presentToast(LocalizedCopy.format("Auto requested — %@", restoreFailureMessage))
            } else if context.hadVerifiedControl {
                presentToast(LocalizedCopy.text("Auto requested — the helper is confirming the return to macOS"))
            } else {
                presentToast("\(capability.title). \(capability.detail)")
            }
        }
    }

    /// Stopping a burst returns fans to macOS without treating that stop as a
    /// manual Auto choice. Keep-cool can re-arm afterward.
    func stopCoolBurst() {
        queueSystemRestore(silent: false, forceHardware: false)
        Task { [weak self] in
            guard let self else { return }
            await self.modeRequestTask?.value
            self.maybeArmComfortCoolingAfterLaunch()
        }
    }

    /// One speed for every fan, as a share of its maximum. The low end is the
    /// slowest speed the hardware allows, never a stopped fan.
    func setManualSpeed(share: Double) {
        guard isExpertUnlocked, share.isFinite, pendingMode != .system else { return }
        let share = min(max(share, 0), 1)
        for fan in snapshot.fans {
            expertRPM[fan.id] = min(max(share * fan.maximumRPM, fan.minimumRPM), fan.maximumRPM)
        }
        expertUsesCurve = false
        applyManual()
    }

    /// Sends what the owner has just set, a speed or a curve. While another
    /// request is on its way it waits for its turn, and is never dropped.
    func applyManual() {
        guard isExpertUnlocked, pendingMode != .system else { return }
        guard pendingMode == nil else {
            manualSpeedIsWaiting = true
            return
        }
        activate(.expert)
    }

    /// The interface already shows the last speed the owner chose. If it was
    /// chosen while this request was on its way, it goes out now.
    private func finishModeRequest(_ generation: UInt) {
        guard generation == controlRequestGeneration else { return }
        pendingMode = nil
        modeRequestTask = nil
        if manualSpeedIsWaiting { activate(.expert) }
    }

    func startCoolBurst() {
        guard pendingMode == nil else { return }
        // Do not early-guard on canControl; the apply(.max) path (and its
        // capabilityLocked) can trigger preflight + Max for reliable full-blast
        // even if the last capability poll showed firmwareLimited.
        invalidateControlWork(cancelModeRequest: true)
        controlRequestGeneration &+= 1
        let generation = controlRequestGeneration
        pendingMode = .max
        modeRequestTask = Task { [weak self] in
            guard let self else { return }
            defer { finishModeRequest(generation) }
            guard generation == controlRequestGeneration, !Task.isCancelled else { return }
            let fans = snapshot.fans
            guard generation == controlRequestGeneration, !Task.isCancelled else { return }
            let result = await controls.apply(mode: .max, fans: fans, targets: [:])
            guard generation == controlRequestGeneration, !Task.isCancelled else { return }
            switch result {
            case .accepted(let confirmedTargets):
                activeMode = .max
                smartBoostStatus = .inactive
                verifiedMacFanTargets = confirmedTargets
                if capability != .ready { capability = .ready }
                let deadline = Date.now.addingTimeInterval(coolBurstDuration)
                control.coolBurstStart = measuredCPUCelsius.map { TrailColumns.Point(at: .now, value: $0) }
                coolBurstUntil = deadline
                scheduleCoolBurstExpiry(at: deadline, expectedGeneration: generation)
                announce(LocalizedCopy.text("Full speed for 10 min"))
            case .unavailable(let newCapability, let message):
                await failSafeAfterControlFailure(
                    capability: newCapability,
                    message: message,
                    expectedGeneration: generation
                )
            }
        }
    }

    func handleSleep() {
        throttleJournal.pauseForSleep()
        queueSystemRestore(silent: true, forceHardware: true)
    }

    func handleWake() {
        throttleJournal.resumeAfterWake()
        wakeSampler()
        Task { [weak self] in
            guard let self else { return }
            await telemetry.resetAfterWake()
            guard !Task.isCancelled else { return }
            await refresh()
            maybeArmComfortCoolingAfterLaunch()
        }
    }

    func unlockExpert() {
        guard capability.canAttemptControl else {
            presentToast(capability.detail)
            return
        }
        isExpertUnlocked = true
        prepareManualSpeeds()
        presentToast(LocalizedCopy.text("Manual controls unlocked — hardware limits still apply"))
    }

    private var keptCurves: [Int: FanCurve] {
        guard usesLiveTelemetry, let data = UserDefaults.standard.data(forKey: Self.curvesDefaultsKey) else { return [:] }
        return (try? JSONDecoder().decode([Int: FanCurve].self, from: data)) ?? [:]
    }

    /// Gives a speed and a curve to each fan that has none. A fan can be read
    /// for the first time after Manual was unlocked, and without a curve it
    /// would not follow the temperature.
    private func prepareManualSpeeds() {
        guard isExpertUnlocked else { return }
        let new = snapshot.fans.filter { expertCurves[$0.id] == nil }
        guard !new.isEmpty else { return }
        let kept = keptCurves
        for fan in new {
            expertRPM[fan.id] = expertRPM[fan.id] ?? min(max(fan.actualRPM, fan.minimumRPM), fan.maximumRPM)
            // Always held to the limits of this fan, whatever was kept.
            expertCurves[fan.id] = (kept[fan.id] ?? FanCurve(points: [
                FanCurvePoint(temperature: 30, rpm: fan.minimumRPM),
                FanCurvePoint(temperature: 60, rpm: max(fan.minimumRPM, fan.maximumRPM * 0.5)),
                FanCurvePoint(temperature: 80, rpm: max(fan.minimumRPM, fan.maximumRPM * 0.78)),
                FanCurvePoint(temperature: 95, rpm: fan.maximumRPM)
            ])).validated(minimumRPM: fan.minimumRPM, maximumRPM: fan.maximumRPM)
        }
    }

    func clearHistory() {
        throttleJournal.clear()
        buildReplay.clear()
        momentRecorder = MomentRecorder()
        historyGeneration &+= 1
        let pendingWrite = historyWriteTask
        let store = historyStore
        let purgeTask = Task {
            await pendingWrite?.value
            await store.purgeAll()
        }
        // The purge itself is part of the ordered write chain. Any telemetry
        // arriving while the clear is in flight waits until deletion finishes.
        historyWriteTask = purgeTask
        Task { [weak self] in
            await purgeTask.value
            guard !Task.isCancelled, let self else { return }
            dashboardHistoryRequestToken &+= 1
            trailRequestToken &+= 1
            dashboardHistoryReloadTask?.cancel()
            dashboardHistoryReloadTask = nil
            trailReloadTask?.cancel()
            trailReloadTask = nil
            history = []
            thermalTrail = []
            historyGeneration &+= 1
            lastDashboardHistoryRefresh = .now
            lastTrailRefresh = .now
            presentToast(LocalizedCopy.text("Local thermal history cleared"))
        }
    }

    /// Public hook for Settings / status UI to force an immediate capability
    /// probe (bypasses the normal throttle). Efficient: only one task at a time.
    func forceCapabilityRefresh() {
        scheduleCapabilityRefreshIfNeeded(force: true)
    }

    /// For a picture of the trail outside the popover and the dashboard.
    func refreshTrail() {
        guard visibleSurfaces.isEmpty else { return }
        Task { thermalTrail = await historyStore.thermalTrail() }
    }

    private func enqueueHistoryRecord(for nextSnapshot: ThermalSnapshot) {
        let sample = nextSnapshot.sample(
            mode: activeMode,
            capability: capability,
            verifiedMacFanTargets: verifiedMacFanTargets
        )
        guard let temperature = sample.displayTemperatureCelsius else { return }

        let rpm = sample.averageActualRPM
        let tempDelta = lastRecordedTemp.map { abs($0 - temperature) } ?? 10
        let rpmDelta: Double
        if let lastRecordedRPM, let rpm {
            rpmDelta = abs(lastRecordedRPM - rpm)
        } else {
            rpmDelta = 100
        }
        guard Self.shouldRecord(
            tempDelta: tempDelta,
            rpmDelta: rpmDelta,
            mode: activeMode,
            sinceLastRecord: sample.timestamp.timeIntervalSince(lastRecordTime)
        ) else { return }

        // Advance the debounce state when the row is enqueued, not when SQLite
        // eventually finishes. A slow rollup therefore cannot enqueue duplicate
        // heartbeats. Each task awaits its predecessor to preserve timestamp order.
        lastRecordedTemp = temperature
        lastRecordedRPM = rpm
        lastRecordTime = sample.timestamp
        enqueueHistoryWrite { await $0.record(sample) }
    }

    private func requestVisibleHistoryReloads(force: Bool) {
        requestDashboardHistoryReload(force: force)
        requestTrailReload(force: force)
    }

    private func requestDashboardHistoryReload(force: Bool) {
        guard visibleSurfaces.contains(.dashboard) else { return }
        guard force || Date.now.timeIntervalSince(lastDashboardHistoryRefresh) >= 30 else { return }
        if dashboardHistoryReloadTask != nil, !force { return }

        dashboardHistoryRequestToken &+= 1
        let token = dashboardHistoryRequestToken
        let range = selectedRange
        let pendingWrite = historyWriteTask
        let store = historyStore
        dashboardHistoryReloadTask?.cancel()
        dashboardHistoryReloadTask = Task { [weak self] in
            await pendingWrite?.value
            guard !Task.isCancelled else { return }
            let nextHistory = await store.samples(for: range)
            guard !Task.isCancelled, let self,
                  token == dashboardHistoryRequestToken,
                  range == selectedRange,
                  visibleSurfaces.contains(.dashboard) else { return }
            if history != nextHistory { history = nextHistory }
            lastDashboardHistoryRefresh = .now
            dashboardHistoryReloadTask = nil
        }
    }

    private func requestTrailReload(force: Bool) {
        guard !visibleSurfaces.isEmpty else { return }
        guard force || Date.now.timeIntervalSince(lastTrailRefresh) >= 30 else { return }
        if trailReloadTask != nil, !force { return }

        trailRequestToken &+= 1
        let token = trailRequestToken
        let pendingWrite = historyWriteTask
        let store = historyStore
        trailReloadTask?.cancel()
        trailReloadTask = Task { [weak self] in
            await pendingWrite?.value
            guard !Task.isCancelled else { return }
            let nextTrail = await store.thermalTrail()
            guard !Task.isCancelled, let self,
                  token == trailRequestToken,
                  !visibleSurfaces.isEmpty else { return }
            if thermalTrail != nextTrail { thermalTrail = nextTrail }
            lastTrailRefresh = .now
            trailReloadTask = nil
        }
    }

    private func scheduleCapabilityRefreshIfNeeded(force: Bool = false) {
        guard capabilityRefreshTask == nil else { return }
        let interval: TimeInterval = usesLiveTelemetry ? (activeMode == .system ? 20 : 5) : 0
        guard force
                || capability == .monitoring
                || Date.now.timeIntervalSince(lastCapabilityRefresh) >= interval else { return }

        capabilityRefreshToken &+= 1
        let token = capabilityRefreshToken
        capabilityRefreshTask = Task { [weak self] in
            guard let self else { return }
            let nextCapability = await controls.capability()
            guard !Task.isCancelled else {
                if token == capabilityRefreshToken { capabilityRefreshTask = nil }
                return
            }
            lastCapabilityRefresh = .now
            let hadOrPendingOverride = activeMode != .system
                || pendingMode.map { $0 != .system } == true
                || !verifiedMacFanTargets.isEmpty
            if capability != nextCapability { capability = nextCapability }
            // Re-arm "keep cool" once control is confirmed available.
            maybeArmComfortCoolingAfterLaunch()

            if !nextCapability.canControl, hadOrPendingOverride, pendingMode == nil {
                // Only force restore from poll when no control request is currently in flight.
                // This prevents polls from aborting an in-progress activate (which can temporarily
                // report !ready during preflight/acquire), so mode selection sticks.
                let context = beginSystemRestore(
                    silent: true,
                    forceHardware: true,
                    capabilityOverride: nextCapability
                )
                await performSystemRestore(context)
            }
            if token == capabilityRefreshToken { capabilityRefreshTask = nil }
        }
    }

    /// Persist a row when something meaningful changed, when MacFan is
    /// actively controlling, or as a 30-second heartbeat. The heartbeat keeps a
    /// perfectly steady machine from producing holes that charts would render
    /// as sleep gaps and that would undercount sustained-heat insights.
    nonisolated static func shouldRecord(
        tempDelta: Double,
        rpmDelta: Double,
        mode: FanMode,
        sinceLastRecord: TimeInterval
    ) -> Bool {
        tempDelta > 0.1 || rpmDelta > 10 || mode != .system || sinceLastRecord >= 30
    }

    /// Fraction of the Cool Burst window still remaining (1 → 0), for the
    /// popover's draining countdown ring. Nil when no burst is active.
    var coolBurstFractionRemaining: Double? {
        guard let coolBurstUntil, coolBurstDuration > 0 else { return nil }
        return max(0, min(1, coolBurstUntil.timeIntervalSinceNow / coolBurstDuration))
    }

    /// For what the screen already shows: VoiceOver says it, and nothing covers
    /// a value.
    private func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    func presentToast(_ message: String) {
        toastTask?.cancel()
        toast = message
        announce(message)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private func invalidateControlWork(cancelModeRequest: Bool) {
        manualSpeedIsWaiting = false
        coolBurstExpiryTask?.cancel()
        coolBurstExpiryTask = nil
        coolBurstUntil = nil
        if cancelModeRequest {
            modeRequestTask?.cancel()
            modeRequestTask = nil
        }
        periodicControlRuleToken &+= 1
        periodicControlRuleTask?.cancel()
        periodicControlRuleTask = nil
        periodicControlRuleNeedsRefresh = false
    }

    /// Cool Burst owns its own deadline instead of depending on the telemetry
    /// loop. If an SMC read stalls, Max still expires. The request generation
    /// makes an old timer harmless after any newer mode, Auto, sleep, or quit
    /// intent; `invalidateControlWork` also cancels it eagerly.
    private func scheduleCoolBurstExpiry(at deadline: Date, expectedGeneration: UInt) {
        coolBurstExpiryTask?.cancel()
        let delay = max(0, deadline.timeIntervalSinceNow)
        coolBurstExpiryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard !Task.isCancelled, let self,
                  expectedGeneration == controlRequestGeneration,
                  coolBurstUntil == deadline,
                  activeMode == .max else { return }

            // Clear the stored reference before beginSystemRestore invalidates
            // control work, so the firing task never cancels itself midway
            // through the final hardware restore.
            coolBurstExpiryTask = nil
            let context = beginSystemRestore(silent: true, forceHardware: true)
            await performSystemRestore(context)
            guard context.generation == controlRequestGeneration else { return }
            presentToast(LocalizedCopy.text("10 minutes are over. macOS drives the fans again."))
            maybeArmComfortCoolingAfterLaunch()
        }
    }

    /// There is one periodic rule worker regardless of telemetry cadence. If a
    /// slow helper write spans several samples, they collapse into one rerun
    /// against the newest snapshot instead of forming an XPC backlog.
    private func schedulePeriodicControlRuleIfNeeded() {
        let needsRule = activeMode == .smartBoost || activeMode == .expert
        // `activeMode` stays on the mode that is leaving until the helper has
        // confirmed the next one. Its rule would reach the fans after that one.
        let isLeaving = pendingMode.map { $0 != activeMode } ?? false
        guard capability.canControl, needsRule, !isLeaving else { return }
        if periodicControlRuleTask != nil {
            periodicControlRuleNeedsRefresh = true
            return
        }

        periodicControlRuleNeedsRefresh = false
        periodicControlRuleToken &+= 1
        let taskToken = periodicControlRuleToken
        let controlGeneration = controlRequestGeneration
        periodicControlRuleTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled,
                  taskToken == periodicControlRuleToken,
                  controlGeneration == controlRequestGeneration {
                await runPeriodicControlRule(expectedGeneration: controlGeneration)
                guard !Task.isCancelled,
                      taskToken == periodicControlRuleToken,
                      controlGeneration == controlRequestGeneration else { return }
                if periodicControlRuleNeedsRefresh {
                    periodicControlRuleNeedsRefresh = false
                    continue
                }
                periodicControlRuleTask = nil
                return
            }
            if taskToken == periodicControlRuleToken { periodicControlRuleTask = nil }
        }
    }

    private func runPeriodicControlRule(expectedGeneration: UInt) async {
        guard expectedGeneration == controlRequestGeneration else { return }
        switch activeMode {
        case .smartBoost:
            await runSmartBoostRule(expectedGeneration: expectedGeneration)
        case .expert:
            await runManualRule(expectedGeneration: expectedGeneration)
        case .system, .max:
            break
        }
    }

    private func runSmartBoostRule(expectedGeneration: UInt) async {
        guard expectedGeneration == controlRequestGeneration,
              activeMode == .smartBoost else { return }
        guard let temperature = snapshot.displayTemperature?.celsius,
              temperature.isFinite else {
            await failSafeAfterControlFailure(
                capability: capability,
                message: LocalizedCopy.text("Smart Boost released — temperature telemetry was lost"),
                expectedGeneration: expectedGeneration
            )
            return
        }

        let wasBoosting = smartBoost.isBoosting
        let shouldBoost = smartBoost.update(temperature: temperature)
        switch (wasBoosting, shouldBoost) {
        case (false, true):
            let fans = snapshot.fans
            guard expectedGeneration == controlRequestGeneration else { return }
            let result = await controls.apply(mode: .max, fans: fans, targets: [:])
            guard expectedGeneration == controlRequestGeneration,
                  activeMode == .smartBoost else { return }
            switch result {
            case .accepted(let confirmedTargets):
                smartBoostStatus = .boosting
                verifiedMacFanTargets = confirmedTargets
                if capability != .ready { capability = .ready }
                presentToast(LocalizedCopy.text("Smart asked for full speed"))
            case .unavailable(let nextCapability, let message):
                await failSafeAfterControlFailure(
                    capability: nextCapability,
                    message: message,
                    expectedGeneration: expectedGeneration
                )
            }
        case (true, false):
            guard expectedGeneration == controlRequestGeneration else { return }
            let result = await controls.restoreSystem()
            guard expectedGeneration == controlRequestGeneration,
                  activeMode == .smartBoost else { return }
            switch result {
            case .accepted:
                smartBoostStatus = .armed
                verifiedMacFanTargets = [:]
                presentToast(LocalizedCopy.text("Cooled down. Smart keeps watching."))
            case .unavailable(let nextCapability, let message):
                await failSafeAfterControlFailure(
                    capability: nextCapability,
                    message: message,
                    expectedGeneration: expectedGeneration
                )
            }
        case (false, false):
            if smartBoostStatus != .armed { smartBoostStatus = .armed }
        case (true, true):
            if smartBoostStatus != .boosting { smartBoostStatus = .boosting }
        }
    }

    /// What Manual needs of a reading, kept in every mode so that it is ready
    /// when Manual starts.
    private func readManualHeat(_ next: ThermalSnapshot) {
        let cpu = next.displayTemperature?.celsius
        curveTemperature.read(cpu, at: next.timestamp)
        thermal.curveCelsius = curveTemperature.celsius
        manualHeatGuard.read([cpu, next.hottest?.celsius].compactMap(\.self).max(), at: next.timestamp)
        // The helper raises the fans by itself when its own sensors say so.
        // Their target then differs from the one that was confirmed.
        if activeMode == .expert, pendingMode == nil, next.timestamp.timeIntervalSince(manualConfirmedAt) > 2,
           !next.fans.isEmpty, next.fans.allSatisfy({ isAtMaximum($0.firmwareTargetRPM, of: $0) }),
           next.fans.contains(where: { !isAtMaximum(verifiedMacFanTargets[$0.id], of: $0) }) {
            manualHeatGuard.raise()
        }
        if control.manualIsRaised != manualHeatGuard.isRaised { control.manualIsRaised = manualHeatGuard.isRaised }
    }

    private func isAtMaximum(_ rpm: Double?, of fan: FanReading) -> Bool {
        rpm.map { $0 >= fan.maximumRPM * 0.985 } ?? false
    }

    /// The helper answers with the targets it has set. Above what was asked
    /// means that it found the Mac too hot.
    private func manualWasConfirmed(asked: [Int: Double]) {
        manualConfirmedAt = .now
        if asked.contains(where: { id, rpm in (verifiedMacFanTargets[id] ?? rpm) > rpm * 1.015 + 60 }) { manualHeatGuard.raise() }
        control.manualIsRaised = manualHeatGuard.isRaised
    }

    private func runManualRule(expectedGeneration: UInt) async {
        guard expectedGeneration == controlRequestGeneration, activeMode == .expert else { return }
        guard let temperature = curveTemperature.celsius, !snapshot.fans.isEmpty else {
            // A fixed speed needs no temperature here: the helper watches its own.
            guard expertUsesCurve else { return }
            await failSafeAfterControlFailure(
                capability: capability,
                message: LocalizedCopy.text("Manual curve released — trustworthy temperature telemetry was lost"),
                expectedGeneration: expectedGeneration
            )
            return
        }

        let proposed = expertTargets()
        let fanSetChanged = Set(proposed.keys) != Set(verifiedMacFanTargets.keys)
        let step = temperature >= CurveTemperature.hot || manualHeatGuard.isRaised || !expertUsesCurve ? 30 : CurveTemperature.smallestStep
        let meaningfullyChanged = proposed.contains { id, rpm in
            guard let previous = verifiedMacFanTargets[id] else { return true }
            return abs(previous - rpm) >= max(previous * 0.015, step)
        }
        guard fanSetChanged || meaningfullyChanged else { return }

        let fans = snapshot.fans
        guard expectedGeneration == controlRequestGeneration else { return }
        let result = await controls.apply(mode: .expert, fans: fans, targets: proposed)
        guard expectedGeneration == controlRequestGeneration,
              activeMode == .expert else { return }
        switch result {
        case .accepted(let confirmedTargets):
            verifiedMacFanTargets = confirmedTargets
            manualWasConfirmed(asked: proposed)
        case .unavailable(let nextCapability, let message):
            await failSafeAfterControlFailure(
                capability: nextCapability,
                message: LocalizedCopy.format("Manual curve released — %@", message),
                expectedGeneration: expectedGeneration
            )
        }
    }

    private func failSafeAfterControlFailure(
        capability nextCapability: ControlCapability,
        message: String,
        expectedGeneration: UInt
    ) async {
        guard expectedGeneration == controlRequestGeneration else { return }
        if keepCoolAtLaunch {
            comfortCoolingRetryAfter = Date().addingTimeInterval(comfortCoolingRetryInterval)
        }
        let context = beginSystemRestore(
            silent: true,
            forceHardware: true,
            capabilityOverride: nextCapability
        )
        await performSystemRestore(context)
        guard context.generation == controlRequestGeneration else { return }
        presentToast(LocalizedCopy.text(message))
    }

    /// From what the owner sent, not from what is being dragged.
    private func expertTargets() -> [Int: Double] {
        Dictionary(uniqueKeysWithValues: snapshot.fans.map { fan in
            let target: Double
            if manualHeatGuard.isRaised {
                target = fan.maximumRPM
            } else if expertUsesCurve, let temperature = curveTemperature.celsius, let curve = sentManual.curves[fan.id] ?? expertCurves[fan.id] {
                target = curve.target(at: temperature, minimumRPM: fan.minimumRPM, maximumRPM: fan.maximumRPM)
            } else {
                target = sentManual.rpm[fan.id] ?? expertRPM[fan.id] ?? fan.actualRPM
            }
            return (fan.id, min(max(target, fan.minimumRPM), fan.maximumRPM))
        })
    }

    private func seedTestHistory() async {
        let now = Date.now
        for index in 0..<60 {
            let progress = Double(index) / 59
            let timestamp = now.addingTimeInterval(-Double(59 - index) * 90)
            // Two short builds, then the climb to the live value, so the chart
            // and the headline agree.
            func hill(_ centre: Double, _ width: Double) -> Double { exp(-pow((progress - centre) / width, 2)) }
            let climb = min(1, max(0, (progress - 0.6) / 0.4))
            let effort = min(1, 0.4 * hill(0.2, 0.07) + 0.25 * hill(0.45, 0.06) + climb * climb * (3 - 2 * climb))
            let target = uiTestScenario?.cpuCelsius ?? 57
            let temperature = target - (target - 38) * 0.55 * (1 - effort)
            let actual = (uiTestScenario?.fanRPM ?? 2_900) * (0.35 + 0.65 * effort)
            await historyStore.record(
                TelemetrySample(
                    timestamp: timestamp,
                    hottestCelsius: temperature,
                    cpuCelsius: temperature,
                    gpuCelsius: temperature - 2,
                    averageActualRPM: actual,
                    averageFirmwareTargetRPM: nil,
                    averageMacFanTargetRPM: nil,
                    mode: .system,
                    capability: uiTestScenario?.capability ?? .helperUnavailable
                )
            )
        }
        if let uiTestScenario {
            await historyStore.seed(minutes: uiTestScenario.pastMonth(until: now), moments: uiTestScenario.pastMoments(until: now), builds: uiTestScenario.pastBuilds(until: now))
            historyGeneration &+= 1
            requestDashboardHistoryReload(force: true)
            refreshTrail()
        }
    }
}
