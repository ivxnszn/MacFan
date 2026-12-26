import Foundation

enum BatteryFlowState: String, Sendable, Equatable {
    case charging
    case discharging
    case connectedIdle
    case unknown

    var title: String {
        switch self {
        case .charging: LocalizedCopy.text("Charging")
        case .discharging: LocalizedCopy.text("On battery")
        case .connectedIdle: LocalizedCopy.text("Connected, not charging")
        case .unknown: LocalizedCopy.text("Battery state unavailable")
        }
    }
}

enum BatteryTelemetryRules {
    static func validMinutes(_ value: Int?) -> Int? {
        guard let value, value > 0, value <= 48 * 60 else { return nil }
        return value
    }

    /// The registry reports a discharge either as a negative number or as the
    /// same bits read without a sign.
    static func signedMilliamps(_ value: NSNumber?) -> Double? {
        value.map { Double($0.int64Value) }
    }

    static func flowState(charging: Bool, onExternalPower: Bool?) -> BatteryFlowState {
        if charging { return .charging }
        guard let onExternalPower else { return .unknown }
        return onExternalPower ? .connectedIdle : .discharging
    }

    static func signedWatts(_ watts: Double?, state: BatteryFlowState) -> Double? {
        guard let watts, watts.isFinite, watts >= 0 else { return nil }
        switch state {
        case .charging: return watts
        case .discharging: return -watts
        // A non-trivial current while macOS says the battery is idle is
        // contradictory telemetry (often a stale current sample). Do not turn
        // it into a confident 0 W reading.
        case .connectedIdle: return watts < 0.25 ? 0 : nil
        case .unknown: return nil
        }
    }

    static func remainingMinutes(
        state: BatteryFlowState,
        timeToFull: Int?,
        timeToEmpty: Int?
    ) -> Int? {
        switch state {
        case .charging: return validMinutes(timeToFull)
        case .discharging: return validMinutes(timeToEmpty)
        case .connectedIdle, .unknown: return nil
        }
    }

    static func healthPercent(nominalCapacity: Int?, designCapacity: Int?) -> Double? {
        guard let nominalCapacity, let designCapacity, nominalCapacity >= 0, designCapacity > 0 else { return nil }
        return min(100, max(0, Double(nominalCapacity) / Double(designCapacity) * 100))
    }

    /// Cycle count is the pack's own CycleCount. DesignCycleCount is a design
    /// rating, not a measured cycle total, so it is never used as a fallback.
    static func measuredCycleCount(_ cycleCount: Int?) -> Int? {
        guard let cycleCount, cycleCount >= 0 else { return nil }
        return cycleCount
    }

    /// Prefer a top-level DesignCapacity, then the nested BatteryData value
    /// reported by newer macOS releases.
    static func designCapacity(topLevel: Int?, nestedBatteryData: Int?) -> Int? {
        if let topLevel, topLevel > 0 { return topLevel }
        if let nestedBatteryData, nestedBatteryData > 0 { return nestedBatteryData }
        return nil
    }
}
