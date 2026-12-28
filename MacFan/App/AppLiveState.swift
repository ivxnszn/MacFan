import Foundation
import Observation

/// Live thermal readings. A view that reads one of these values is redrawn
/// when that value changes, and only then.
@MainActor
@Observable
final class ThermalLiveState {
    var snapshot: ThermalSnapshot = .unavailable
    var measuredCPUCelsius: Double?
    /// What a Manual curve answers to. Short peaks are smoothed out of it.
    var curveCelsius: Double?
    /// The colour of every surface, and whether macOS is slowing this Mac.
    /// One owner, so the menu bar, the popover and the window always agree.
    private(set) var mood: PixelMood = .silent
    private(set) var isUnderPressure = false
    /// What macOS says of the heat, from 0 to 3.
    private(set) var pressureLevel = 0
    /// Counts readings. Two equal readings in a row still count as two.
    var measurementSerial: UInt = 0
    var history: [TelemetrySample] = [] {
        didSet { historyRevision &+= 1 }
    }
    /// Counts the times the history changed, for what is computed from it.
    private(set) var historyRevision: UInt = 0
    var thermalTrail: [TelemetrySample] = []
    /// The last ten minutes of load, for the curves of the Lines style.
    var vitalsTrail = VitalsTrail()
    var selectedRange: HistoryRange = .day {
        didSet {
            guard selectedRange != oldValue else { return }
            onRangeChange?()
        }
    }
    var isDashboardVisible = false
    var historyGeneration: UInt = 0
    @ObservationIgnored var onRangeChange: (() -> Void)?

    func updateMood(thermalStateRaw: Int) {
        let pressure = ThermalStatusCopy.reportsPressure(thermalStateRaw: thermalStateRaw)
        let next = mood.next(cpuCelsius: measuredCPUCelsius, thermalPressure: pressure)
        if isUnderPressure != pressure { isUnderPressure = pressure }
        if pressureLevel != thermalStateRaw { pressureLevel = thermalStateRaw }
        if mood != next { mood = next }
    }
}

/// Fan-control state shown by the popover, the window and Settings.
@MainActor
@Observable
final class ControlLiveState {
    var capability: ControlCapability = .monitoring
    var activeMode: FanMode = .system
    var pendingMode: FanMode?
    var smartBoostPolicy = SmartBoostPolicy() {
        didSet {
            guard smartBoostPolicy != oldValue else { return }
            onPolicyChange?()
        }
    }
    var smartBoostStatus: SmartBoostStatus = .inactive
    var isExpertUnlocked = false
    /// Someone pressed Manual while it was locked. The window asks for it.
    var asksToUnlockManual = false
    /// What the owner is choosing. The fans may not have it yet.
    var expertRPM: [Int: Double] = [:]
    /// The targets the helper has accepted and read back.
    var appliedTargets: [Int: Double] = [:]
    var expertCurves: [Int: FanCurve] = [:] {
        didSet {
            guard expertCurves != oldValue, !oldValue.isEmpty else { return }
            onCurvesChange?(expertCurves)
        }
    }
    var expertUsesCurve = false
    /// The Mac is too hot for the speed the owner chose, so Manual runs at full
    /// speed until it has cooled.
    var manualIsRaised = false
    var toast: String?
    var coolBurstUntil: Date? {
        didSet { if coolBurstUntil == nil { coolBurstStart = nil } }
    }
    /// When it began and how hot the CPU was, so the interface can say what it
    /// achieved. Nil without a reading.
    var coolBurstStart: TrailColumns.Point?
    /// The owner picked Auto by hand, which pauses keep-cool until re-engaged.
    var keepCoolIsPaused = false
    var keepCoolAtLaunch = false {
        didSet {
            guard keepCoolAtLaunch != oldValue else { return }
            onKeepCoolChange?(keepCoolAtLaunch)
        }
    }
    @ObservationIgnored var onPolicyChange: (() -> Void)?
    @ObservationIgnored var onCurvesChange: (([Int: FanCurve]) -> Void)?
    @ObservationIgnored var onKeepCoolChange: ((Bool) -> Void)?

    /// Keep-cool is on, but the fans have not been checked on this start and
    /// the Mac is not hot, so nothing runs yet.
    var keepCoolWaitsForHeat: Bool {
        keepCoolAtLaunch && !keepCoolIsPaused && capability == .firmwareLimited && activeMode == .system
    }

    /// MacFan has the fans or is asking for them. The way back to Auto stays on
    /// screen then, whatever the sensors say.
    var holdsFans: Bool { activeMode != .system || pendingMode != nil }
}

/// What a developer looks for: who uses the power, and which ports are open.
@MainActor
@Observable
final class CoderLiveState {
    var projectEnergy: [ProjectEnergyGroup] = []
    var listeningPorts: [ListeningPort] = []
    var systemWatts: Double?
}
