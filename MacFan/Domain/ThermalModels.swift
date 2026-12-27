import Foundation

enum FanMode: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case system
    case smartBoost
    case max
    case expert

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: LocalizedCopy.text("System")
        case .smartBoost: LocalizedCopy.text("Smart Boost")
        case .max: LocalizedCopy.text("Max")
        case .expert: LocalizedCopy.text("Manual")
        }
    }

    var subtitle: String {
        switch self {
        case .system: LocalizedCopy.text("macOS decides")
        case .smartBoost: LocalizedCopy.text("Heat-aware max")
        case .max: LocalizedCopy.text("Full cooling")
        case .expert: LocalizedCopy.text("Manual curve")
        }
    }
}

enum ControlCapability: String, Codable, Equatable, Sendable {
    case monitoring
    case helperUnavailable
    case externalController
    case firmwareLimited
    case ready

    var title: String {
        switch self {
        case .monitoring: LocalizedCopy.text("Checking fan control…")
        case .helperUnavailable: LocalizedCopy.text("Reading only")
        case .externalController: LocalizedCopy.text("Another app controls the fans")
        case .firmwareLimited: LocalizedCopy.text("Fans not checked yet")
        case .ready: LocalizedCopy.text("Control ready")
        }
    }

    /// Why, and what still works, in the words every surface shares.
    var detail: String {
        switch self {
        case .monitoring:
            LocalizedCopy.text("This takes a moment after launch.")
        case .helperUnavailable:
            LocalizedCopy.text("Temperatures, projects and history work. Changing fan speeds needs the MacFan helper.")
        case .externalController:
            LocalizedCopy.text("MacFan only reads while another fan app is installed, so two controllers never fight over the fans.")
        case .firmwareLimited:
            LocalizedCopy.text("The first mode you choose runs the fans at full speed for a few seconds, to check that they obey.")
        case .ready:
            LocalizedCopy.text("Every fan returns to Auto when MacFan quits or loses its connection.")
        }
    }

    /// The next step, empty when there is nothing to do.
    var howToFix: String {
        switch self {
        case .helperUnavailable:
            LocalizedCopy.text("Install the helper from Settings. It asks for your password once.")
        case .externalController:
            LocalizedCopy.text("Quit and remove the other app, then install the MacFan helper.")
        case .firmwareLimited:
            LocalizedCopy.text("If that check fails, repair the helper.")
        case .monitoring, .ready:
            ""
        }
    }

    var actionLabel: String {
        switch self {
        case .externalController: LocalizedCopy.text("Remove other controller & repair")
        default: LocalizedCopy.text("Install or repair helper")
        }
    }

    var canControl: Bool { self == .ready }
    /// A helper that has not preflighted yet is reported as firmware-limited
    /// because capability polls must not spin the fans. Explicit Max, Smart,
    /// Manual, and Cool Burst may still be attempted.
    var canAttemptControl: Bool { self == .ready || self == .firmwareLimited }
}

enum SmartBoostStatus: String, Codable, Equatable, Sendable {
    case inactive
    case armed
    case boosting

    var title: String {
        switch self {
        case .inactive: LocalizedCopy.text("Off")
        case .armed: LocalizedCopy.text("Armed")
        case .boosting: LocalizedCopy.text("Boosting")
        }
    }
}

struct FanReading: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    var name: String
    var actualRPM: Double
    var minimumRPM: Double
    var maximumRPM: Double
    /// `F#Tg` is firmware telemetry. It is not a request made by MacFan.
    var firmwareTargetRPM: Double?

    /// The reported maximum remains the strict safety ceiling for future writes.
    /// Some firmware revisions can momentarily report an actual RPM above it, so
    /// visual meters must have a separate display ceiling.
    var displayCeilingRPM: Double {
        max(maximumRPM, actualRPM, firmwareTargetRPM ?? 0, minimumRPM + 1)
    }

    /// Every meter counts from standing still, so a speed reads the same
    /// everywhere and a fan that turns never looks stopped.
    var share: Double { share(of: actualRPM) }
    var targetShare: Double? { firmwareTargetRPM.map(share(of:)) }

    private func share(of rpm: Double) -> Double {
        let share = rpm / displayCeilingRPM
        return share.isFinite ? min(1, max(0, share)) : 0
    }

    var hasObservedOverspeed: Bool { actualRPM > maximumRPM * 1.005 }
    var displayActual: String { "\(Int(actualRPM.rounded()))" }
    var displayFirmwareTarget: String { firmwareTargetRPM.map { "\(Int($0.rounded()))" } ?? "Auto" }
}

extension [FanReading] {
    /// How fast the fans turn together, from 0 when they stand still to 1.
    var averageShare: Double { isEmpty ? 0 : map(\.share).reduce(0, +) / Double(count) }
}

struct SensorReading: Identifiable, Codable, Hashable, Sendable {
    let key: String
    var name: String
    var celsius: Double
    var id: String { key }
}

struct TelemetrySample: Identifiable, Codable, Hashable, Sendable {
    var timestamp: Date
    var hottestCelsius: Double?
    var cpuCelsius: Double?
    var gpuCelsius: Double?
    var averageActualRPM: Double?
    /// Firmware-reported fan target (for example `F#Tg`), not a MacFan command.
    var averageFirmwareTargetRPM: Double?
    /// Bucket extremes preserved by history aggregation so short spikes survive
    /// downsampling. Live (unaggregated) samples leave these nil.
    var minCelsius: Double?
    var maxCelsius: Double?
    /// CPU-specific extremes. These intentionally remain separate from
    /// `minCelsius` / `maxCelsius`, which describe the hottest available sensor.
    /// Keeping both prevents a brief CPU spike from disappearing in long-range
    /// history when another die happens to own the headline temperature.
    var minCPUCelsius: Double? = nil
    var maxCPUCelsius: Double? = nil
    var minRPM: Double?
    var maxRPM: Double?
    /// Amount of actually observed time represented by an aggregate. History
    /// caps the contribution of every sample interval, so sleep and telemetry
    /// outages never count as continuous coverage.
    var recordedCoverageSeconds: TimeInterval? = nil
    /// Exact additive durations within `recordedCoverageSeconds`, when supplied
    /// by the history store. Legacy rows leave these values nil rather than
    /// inventing a distribution that was never recorded.
    var modeDurations: [FanMode: TimeInterval]? = nil
    var thermalBandDurations: [ThermalBand: TimeInterval]? = nil
    /// Present only after a future helper verifies a MacFan-issued command.
    var averageMacFanTargetRPM: Double?
    var mode: FanMode
    var capability: ControlCapability

    var id: Date { timestamp }
    var displayTemperatureCelsius: Double? { cpuCelsius ?? hottestCelsius }
    var displayMinimumTemperatureCelsius: Double? {
        cpuCelsius != nil ? (minCPUCelsius ?? cpuCelsius) : (minCelsius ?? hottestCelsius)
    }
    var displayMaximumTemperatureCelsius: Double? {
        cpuCelsius != nil ? (maxCPUCelsius ?? cpuCelsius) : (maxCelsius ?? hottestCelsius)
    }

    static let empty = TelemetrySample(
        timestamp: .now,
        hottestCelsius: nil,
        cpuCelsius: nil,
        gpuCelsius: nil,
        averageActualRPM: nil,
        averageFirmwareTargetRPM: nil,
        averageMacFanTargetRPM: nil,
        mode: .system,
        capability: .monitoring
    )
}

struct ThermalSnapshot: Sendable {
    var timestamp: Date
    var hottest: SensorReading?
    var cpu: SensorReading?
    var gpu: SensorReading?
    var fans: [FanReading]
    var sensors: [SensorReading]
    var sourceStatus: String
    var displayTemperature: SensorReading? { cpu ?? hottest }

    /// UI updates do not need to follow sub-degree sensor noise or single-RPM
    /// tachometer jitter. Raw snapshots are still used for history/control;
    /// this gate only prevents SwiftUI invalidation when the presentation is
    /// visually unchanged.
    func isVisuallyEquivalent(to other: ThermalSnapshot) -> Bool {
        func temperatureBucket(_ value: Double) -> Int { Int((value * 2).rounded()) }
        func sensorMatches(_ lhs: SensorReading?, _ rhs: SensorReading?) -> Bool {
            switch (lhs, rhs) {
            case (nil, nil):
                true
            case let (lhs?, rhs?):
                lhs.key == rhs.key &&
                lhs.name == rhs.name &&
                temperatureBucket(lhs.celsius) == temperatureBucket(rhs.celsius)
            default:
                false
            }
        }

        guard sourceStatus == other.sourceStatus,
              sensors.count == other.sensors.count,
              fans.count == other.fans.count,
              sensorMatches(cpu, other.cpu),
              sensorMatches(gpu, other.gpu),
              sensorMatches(hottest, other.hottest) else { return false }

        // Fan discovery order is not a visual change. Stable identity, hardware
        // limits, labels and presentation-bucketed live values are.
        let lhsFans = fans.sorted { $0.id < $1.id }
        let rhsFans = other.fans.sorted { $0.id < $1.id }
        return zip(lhsFans, rhsFans).allSatisfy {
            $0.0.id == $0.1.id &&
            $0.0.name == $0.1.name &&
            $0.0.minimumRPM == $0.1.minimumRPM &&
            $0.0.maximumRPM == $0.1.maximumRPM &&
            Int(($0.0.actualRPM / 25).rounded()) == Int(($0.1.actualRPM / 25).rounded()) &&
            Int((($0.0.firmwareTargetRPM ?? -1) / 25.0).rounded()) == Int((($0.1.firmwareTargetRPM ?? -1) / 25.0).rounded())
        }
    }

    // Centralized lightweight averages to avoid repeated map/reduce across UI + history
    var averageActualRPM: Double? {
        fans.isEmpty ? nil : fans.map(\.actualRPM).reduce(0, +) / Double(fans.count)
    }
    var averageFirmwareTargetRPM: Double? {
        let targets = fans.compactMap(\.firmwareTargetRPM)
        return targets.isEmpty ? nil : targets.reduce(0, +) / Double(targets.count)
    }

    static let unavailable = ThermalSnapshot(
        timestamp: .now,
        hottest: nil,
        cpu: nil,
        gpu: nil,
        fans: [],
        sensors: [],
        sourceStatus: LocalizedCopy.text("Looking for Apple SMC telemetry…")
    )

    func sample(mode: FanMode, capability: ControlCapability, verifiedMacFanTargets: [Int: Double] = [:]) -> TelemetrySample {
        let macFanTargets = fans.compactMap { verifiedMacFanTargets[$0.id] }
        let macFanTarget = macFanTargets.isEmpty ? nil : macFanTargets.reduce(0, +) / Double(macFanTargets.count)
        return TelemetrySample(
            timestamp: timestamp,
            hottestCelsius: hottest?.celsius,
            cpuCelsius: cpu?.celsius,
            gpuCelsius: gpu?.celsius,
            averageActualRPM: averageActualRPM,
            averageFirmwareTargetRPM: averageFirmwareTargetRPM,
            averageMacFanTargetRPM: macFanTarget,
            mode: mode,
            capability: capability
        )
    }
}

struct FanCurvePoint: Codable, Hashable, Sendable, Identifiable {
    var temperature: Double
    var rpm: Double
    var id: Double { temperature }
}

struct FanCurve: Codable, Hashable, Sendable {
    var points: [FanCurvePoint]

    func validated(minimumRPM: Double, maximumRPM: Double, thermalCeiling: Double = 95) -> FanCurve {
        let safeMinimum = minimumRPM.isFinite ? max(minimumRPM, 0) : 0
        let safeMaximum = maximumRPM.isFinite ? max(maximumRPM, safeMinimum) : safeMinimum
        let safeCeiling = thermalCeiling.isFinite ? max(thermalCeiling, 30) : 95

        // Treat curve data as untrusted even though it normally originates in our UI.
        // Coalescing after clamping also handles distinct out-of-range points that both
        // land on the 30 C or ceiling breakpoint. At a duplicate temperature, retain
        // the faster value; cooling is the conservative resolution.
        var rpmByTemperature: [Double: Double] = [:]
        for point in points where point.temperature.isFinite && point.rpm.isFinite {
            let temperature = min(max(point.temperature, 30), safeCeiling)
            let rpm = min(max(point.rpm, safeMinimum), safeMaximum)
            rpmByTemperature[temperature] = max(rpmByTemperature[temperature] ?? safeMinimum, rpm)
        }

        var result = rpmByTemperature
            .map { FanCurvePoint(temperature: $0.key, rpm: $0.value) }
            .sorted { $0.temperature < $1.temperature }

        // A cooling curve must never request a slower fan as temperature rises.
        var previousRPM = safeMinimum
        for index in result.indices {
            result[index].rpm = max(result[index].rpm, previousRPM)
            previousRPM = result[index].rpm
        }

        if result.last?.temperature ?? 0 < safeCeiling {
            result.append(FanCurvePoint(temperature: safeCeiling, rpm: safeMaximum))
        } else if !result.isEmpty {
            result[result.count - 1].rpm = safeMaximum
        } else {
            result = [FanCurvePoint(temperature: safeCeiling, rpm: safeMaximum)]
        }
        return FanCurve(points: result)
    }

    func target(at temperature: Double, minimumRPM: Double, maximumRPM: Double, thermalCeiling: Double = 95) -> Double {
        let safe = validated(minimumRPM: minimumRPM, maximumRPM: maximumRPM, thermalCeiling: thermalCeiling).points
        guard let first = safe.first else { return maximumRPM }
        guard temperature > first.temperature else { return first.rpm }

        for (lower, upper) in zip(safe, safe.dropFirst()) where temperature <= upper.temperature {
            let fraction = (temperature - lower.temperature) / max(upper.temperature - lower.temperature, 0.001)
            return lower.rpm + (upper.rpm - lower.rpm) * fraction
        }
        return safe.last?.rpm ?? maximumRPM
    }
}

enum ThermalPalette {
    /// Canonical thermal boundaries shared by UI color mapping and history
    /// classification. Keeping the values here prevents chart bands, insights,
    /// and persisted duration summaries from drifting apart over time.
    static let indigoMinimum = 56.0
    static let violetMinimum = 70.0
    static let amberMinimum = 80.0
    static let hotMinimum = 85.0

    static func band(for celsius: Double?) -> ThermalBand {
        guard let celsius else { return .muted }
        switch celsius {
        case ..<indigoMinimum: return .cool
        case indigoMinimum..<violetMinimum: return .indigo
        case violetMinimum..<amberMinimum: return .violet
        case amberMinimum..<hotMinimum: return .amber
        default: return .hot
        }
    }
}

enum ThermalBand: String, CaseIterable, Codable, Hashable, Sendable {
    case muted, cool, indigo, violet, amber, hot

    var label: String {
        switch self {
        case .muted: LocalizedCopy.text("Waiting")
        case .cool: LocalizedCopy.text("Cool")
        case .indigo: LocalizedCopy.text("Balanced")
        case .violet: LocalizedCopy.text("Warm")
        case .amber: LocalizedCopy.text("Elevated")
        case .hot: LocalizedCopy.text("Hot")
        }
    }
}
