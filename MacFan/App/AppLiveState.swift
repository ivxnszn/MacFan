import Combine
import Foundation

/// Live thermal readings. Views that only draw temperatures observe this
/// object, so a toast or a port list cannot redraw the chart.
@MainActor
final class ThermalLiveState: ObservableObject {
    @Published var snapshot: ThermalSnapshot = .unavailable
    @Published var measuredCPUCelsius: Double?
    /// The colour of every surface, and whether macOS is slowing this Mac.
    /// One owner, so the menu bar, the popover and the window always agree.
    @Published private(set) var mood: PixelMood = .silent
    @Published private(set) var isUnderPressure = false
    @Published var measurementSerial: UInt = 0
    @Published var history: [TelemetrySample] = []
    @Published var thermalTrail: [TelemetrySample] = []
    @Published var selectedRange: HistoryRange = .hour {
        didSet {
            guard selectedRange != oldValue else { return }
            onRangeChange?()
        }
    }
    @Published var isDashboardVisible = false
    var onRangeChange: (() -> Void)?

    func updateMood(thermalStateRaw: Int) {
        let pressure = ThermalStatusCopy.reportsPressure(thermalStateRaw: thermalStateRaw)
        let next = mood.next(cpuCelsius: measuredCPUCelsius, thermalPressure: pressure)
        if isUnderPressure != pressure { isUnderPressure = pressure }
        if mood != next { mood = next }
    }
}

/// Fan-control state shown by the popover, sidebar, and Settings.
@MainActor
final class ControlLiveState: ObservableObject {
    @Published var capability: ControlCapability = .monitoring
    @Published var activeMode: FanMode = .system
    @Published var pendingMode: FanMode?
    @Published var smartBoostPolicy = SmartBoostPolicy() {
        didSet {
            guard smartBoostPolicy != oldValue else { return }
            onPolicyChange?()
        }
    }
    @Published var smartBoostStatus: SmartBoostStatus = .inactive
    @Published var isExpertUnlocked = false
    @Published var expertRPM: [Int: Double] = [:]
    @Published var expertCurves: [Int: FanCurve] = [:]
    @Published var expertUsesCurve = false
    @Published var toast: String?
    @Published var coolBurstUntil: Date?
    /// The owner picked Auto by hand, which pauses keep-cool until re-engaged.
    @Published var keepCoolIsPaused = false
    @Published var keepCoolAtLaunch = false {
        didSet {
            guard keepCoolAtLaunch != oldValue else { return }
            onKeepCoolChange?(keepCoolAtLaunch)
        }
    }
    var onPolicyChange: (() -> Void)?
    var onKeepCoolChange: ((Bool) -> Void)?

    var isMonitoringOnly: Bool { capability.isMonitoringOnly }

    /// Keep-cool is on, but the fans have not been checked on this start and
    /// the Mac is not hot, so nothing runs yet.
    var keepCoolWaitsForHeat: Bool {
        keepCoolAtLaunch && !keepCoolIsPaused && capability == .firmwareLimited && activeMode == .system
    }
}

/// Coder diagnostics. A new port list must not redraw the thermal chart.
@MainActor
final class CoderLiveState: ObservableObject {
    @Published var projectEnergy: [ProjectEnergyGroup] = []
    @Published var listeningPorts: [ListeningPort] = []
    @Published var systemWatts: Double?
}

/// Holds the action model without publishing. SwiftUI views observe the
/// narrower live states instead of one object that changes on every message.
@MainActor
final class AppSession: ObservableObject {
    let model: AppModel

    init(model: AppModel) {
        self.model = model
    }
}
