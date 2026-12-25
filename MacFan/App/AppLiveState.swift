import Combine
import Foundation

/// Live thermal readings. Views that only draw temperatures observe this
/// object, so a toast or a port list cannot redraw the chart.
@MainActor
final class ThermalLiveState: ObservableObject {
    @Published var snapshot: ThermalSnapshot = .unavailable
    @Published var measuredCPUCelsius: Double?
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
    @Published var keepCoolAtLaunch = false {
        didSet {
            guard keepCoolAtLaunch != oldValue else { return }
            onKeepCoolChange?(keepCoolAtLaunch)
        }
    }
    var onPolicyChange: (() -> Void)?
    var onKeepCoolChange: ((Bool) -> Void)?

    var isMonitoringOnly: Bool { capability.isMonitoringOnly }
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
