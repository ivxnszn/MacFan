import Foundation
import Observation

/// Live thermal readings. A view that reads one of these values is redrawn
/// when that value changes, and only then.
@MainActor
@Observable
final class ThermalLiveState {
    var snapshot: ThermalSnapshot = .unavailable
    var measuredCPUCelsius: Double?
    /// The colour of every surface, and whether macOS is slowing this Mac.
    /// One owner, so the menu bar, the popover and the window always agree.
    private(set) var mood: PixelMood = .silent
    private(set) var isUnderPressure = false
    /// Counts readings. Two equal readings in a row still count as two.
    var measurementSerial: UInt = 0
    var history: [TelemetrySample] = []
    var thermalTrail: [TelemetrySample] = []
    /// The last ten minutes of load, for the curves of the Lines style.
    var vitalsTrail = VitalsTrail()
    var selectedRange: HistoryRange = .hour {
        didSet {
            guard selectedRange != oldValue else { return }
            onRangeChange?()
        }
    }
    var isDashboardVisible = false
    @ObservationIgnored var onRangeChange: (() -> Void)?

    func updateMood(thermalStateRaw: Int) {
        let pressure = ThermalStatusCopy.reportsPressure(thermalStateRaw: thermalStateRaw)
        let next = mood.next(cpuCelsius: measuredCPUCelsius, thermalPressure: pressure)
        if isUnderPressure != pressure { isUnderPressure = pressure }
        if mood != next { mood = next }
    }
}

/// Fan-control state shown by the popover, sidebar, and Settings.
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
    /// What the owner is choosing. The fans may not have it yet.
    var expertRPM: [Int: Double] = [:]
    /// The targets the helper has accepted and read back.
    var appliedTargets: [Int: Double] = [:]
    var expertCurves: [Int: FanCurve] = [:]
    var expertUsesCurve = false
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
    @ObservationIgnored var onKeepCoolChange: ((Bool) -> Void)?

    /// Keep-cool is on, but the fans have not been checked on this start and
    /// the Mac is not hot, so nothing runs yet.
    var keepCoolWaitsForHeat: Bool {
        keepCoolAtLaunch && !keepCoolIsPaused && capability == .firmwareLimited && activeMode == .system
    }
}

/// What a developer looks for: who uses the power, and which ports are open.
@MainActor
@Observable
final class CoderLiveState {
    var projectEnergy: [ProjectEnergyGroup] = []
    var listeningPorts: [ListeningPort] = []
    var systemWatts: Double?
}
