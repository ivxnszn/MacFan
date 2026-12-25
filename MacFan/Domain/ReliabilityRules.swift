import Foundation

/// When a hardware preflight (fans to maximum) may run.
/// Capability polls never start a preflight: that would spin the fans without
/// an explicit owner action. Explicit Smart / Max / Manual / Cool Burst may.
enum PreflightPolicy {
    static let initialBackoff: TimeInterval = 30
    static let maximumBackoff: TimeInterval = 15 * 60
    static let maximumAttempts = 5

    static func shouldStart(
        trigger: Trigger,
        preflightPassed: Bool,
        inProgress: Bool,
        consecutiveFailures: Int,
        lastAttempt: Date?,
        now: Date
    ) -> Bool {
        guard trigger == .explicitControlRequest else { return false }
        guard !preflightPassed, !inProgress else { return false }
        guard consecutiveFailures < maximumAttempts else { return false }
        guard let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= backoff(afterFailures: consecutiveFailures)
    }

    static func backoff(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        let scaled = initialBackoff * pow(2, Double(failures - 1))
        return min(maximumBackoff, scaled)
    }

    enum Trigger: Equatable, Sendable {
        case capabilityPoll
        case explicitControlRequest
    }
}

/// Keep-cool re-arms from the persisted preference after launch, wake, or a
/// delayed helper becoming ready. A manual return to Auto suppresses re-arm
/// until the owner turns keep-cool on again.
enum ComfortCoolingPolicy {
    ///
    /// Arming on a helper that has not passed its hardware check runs that
    /// check, and the check holds the fans at maximum for several seconds.
    /// Nobody asked for that on a cool Mac, so an unverified helper is only
    /// armed once the CPU is hot enough for keep-cool to want Max anyway.
    static func shouldRearm(
        preferenceEnabled: Bool,
        suppressedByManualAuto: Bool,
        controlIsVerified: Bool,
        controlCanBeAttempted: Bool,
        cpuCelsius: Double?,
        triggerCelsius: Double,
        activeModeIsSystem: Bool,
        hasPendingMode: Bool,
        retryAfter: Date? = nil,
        now: Date = .now
    ) -> Bool {
        if let retryAfter, now < retryAfter { return false }
        guard preferenceEnabled, !suppressedByManualAuto, activeModeIsSystem, !hasPendingMode else { return false }
        if controlIsVerified { return true }
        guard controlCanBeAttempted, let cpuCelsius, cpuCelsius.isFinite else { return false }
        return cpuCelsius >= triggerCelsius
    }
}

/// A restore is successful only when hardware Auto was confirmed *and* no
/// restore is still pending. Clearing the lease is not confirmation.
enum RestoreConfirmation {
    static func succeeded(hardwareRestored: Bool, restorePending: Bool) -> Bool {
        hardwareRestored && !restorePending
    }

    /// When the SMC cannot be reopened, success is allowed only if nothing
    /// was owed: no active override and no pending restore.
    static func succeededWithoutHardware(
        hadActiveOverride: Bool,
        restorePending: Bool
    ) -> Bool {
        !hadActiveOverride && !restorePending
    }
}

/// Copy and indicators must follow a real macOS thermal signal. A missing
/// sample is unknown, never "nominal" or a green health dot.
enum ThermalStatusCopy {
    static func reportsPressure(thermalStateRaw: Int?) -> Bool {
        guard let thermalStateRaw else { return false }
        return thermalStateRaw >= 2
    }

    static func systemHeaderTitle(thermalStateRaw: Int?) -> String {
        guard let thermalStateRaw else { return LocalizedCopy.text("Waiting for thermal state") }
        if thermalStateRaw <= 0 { return LocalizedCopy.text("Your Mac is running normally") }
        if thermalStateRaw == 1 { return LocalizedCopy.text("macOS reports a fair thermal state") }
        return LocalizedCopy.text("macOS reports thermal pressure")
    }

    enum HealthDot: Equatable, Sendable {
        case unknown
        case nominal
        case fair
        case serious
    }

    static func healthDot(thermalStateRaw: Int?) -> HealthDot {
        guard let thermalStateRaw else { return .unknown }
        if thermalStateRaw >= 2 { return .serious }
        if thermalStateRaw == 1 { return .fair }
        return .nominal
    }
}

/// Dynamic SMC discovery filters by temperature type *before* applying the
/// safety cap, so a run of non-temperature `T*` keys cannot hide later sensors.
enum SensorKeySelection {
    static let dynamicLimit = 48
    static let temperatureTypes: Set<String> = ["sp78", "flt ", "flt"]

    static func dynamicTemperatureKeys(
        enumerated: [String],
        typeOf: (String) -> String?
    ) -> [String] {
        enumerated
            .filter { $0.first == "T" }
            .sorted()
            .filter { key in
                guard let type = typeOf(key) else { return false }
                return temperatureTypes.contains(type)
            }
            .prefix(dynamicLimit)
            .map { $0 }
    }
}

/// Long-range history stitches rolled-up buckets with the still-raw 24 h
/// window. The junction bucket must come from exactly one side.
enum HistoryQueryBounds {
    static func rawWindowStart(now: Date, rawRetention: TimeInterval) -> Date {
        now.addingTimeInterval(-rawRetention)
    }

    static func tierIncludes(bucket: Date, rawWindowStart: Date) -> Bool {
        bucket < rawWindowStart
    }

    static func rawIncludes(timestamp: Date, rangeStart: Date, rawWindowStart: Date) -> Bool {
        timestamp >= max(rangeStart, rawWindowStart)
    }
}

enum MemoryUsage {
    /// Activity Monitor "Memory Used": app (internal − purgeable) + wired + compressed.
    static func usedBytes(
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        pageSize: UInt64
    ) -> UInt64 {
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        return (appPages + wiredPages + compressorPages) * pageSize
    }
}

enum NetworkInterfaceFilter {
    /// Physical Ethernet / Wi-Fi names on Apple Silicon. Virtual, loopback,
    /// Apple Wireless Direct, and tunnels are excluded so a VPN cannot inflate
    /// the reported throughput.
    static func isPhysical(_ name: String) -> Bool {
        name.hasPrefix("en") && name.dropFirst(2).allSatisfy(\.isNumber)
    }
}

enum ChartTimebase {
    /// X position from timestamps so a measurement gap stays a visible gap.
    static func xPositions(timestamps: [Date], plotMinX: Double, plotWidth: Double) -> [Double] {
        guard let first = timestamps.first, let last = timestamps.last else { return [] }
        let span = last.timeIntervalSince(first)
        guard span > 0 else {
            return timestamps.map { _ in plotMinX }
        }
        return timestamps.map { timestamp in
            plotMinX + plotWidth * timestamp.timeIntervalSince(first) / span
        }
    }
}

enum InstallerCommand {
    static func arguments(replacingCompetingController: Bool) -> [String] {
        replacingCompetingController ? ["--replace-macs-fan-control"] : []
    }
}

enum AlertSamplePolicy {
    /// Heat alerts are evaluated on every measurement. A gap longer than the
    /// sustain window is a hole: the sustain clock must restart afterwards.
    /// Idle sampling is 15 s. A hole longer than 90 s is sleep or a stall,
    /// not a late tick, so the sustain clock must restart afterwards.
    static let gapResetsSustain: TimeInterval = 90

    static func shouldResetSustain(previous: Date?, current: Date) -> Bool {
        guard let previous else { return false }
        return current.timeIntervalSince(previous) > gapResetsSustain
    }
}
