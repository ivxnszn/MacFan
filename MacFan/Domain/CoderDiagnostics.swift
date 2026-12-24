import Foundation

/// Portable rules for the coder diagnostics. macOS readers live outside this
/// file so Linux CI can still prove grouping, termination safety, and copy.
enum CoderDiagnostics {
    static let cliSchemaVersion = 1
    static let profileSchemaVersion = 1

    static let buildProcessNames: Set<String> = [
        "swift-frontend", "swift-build", "swiftc", "xcodebuild", "clang",
        "cargo", "rustc", "node", "npm", "yarn", "pnpm", "go", "javac", "gradle"
    ]

    static func isBuildProcess(_ name: String) -> Bool {
        let base = (name as NSString).lastPathComponent.lowercased()
        return buildProcessNames.contains(base)
    }

    /// Walks parents until a `.git` entry is found. The caller supplies the
    /// filesystem so tests do not need a real checkout.
    static func gitRoot(
        startingAt path: String,
        hasGitMarker: (String) -> Bool,
        parent: (String) -> String?
    ) -> String? {
        var current = path
        var hops = 0
        while hops < 64 {
            if hasGitMarker(current) { return current }
            guard let next = parent(current), next != current else { return nil }
            current = next
            hops += 1
        }
        return nil
    }

    static func projectName(forRoot root: String) -> String {
        let name = (root as NSString).lastPathComponent
        return name.isEmpty ? root : name
    }

    /// A zero watt reading can mean the SMC key is missing or frozen.
    /// Only a positive finite value is treated as a live measurement.
    static func liveWatts(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0.05 else { return nil }
        return value
    }

    static let powerKeys = ["PSTR", "PDTR", "PD0R"]

    static func firstLivePower(readings: [String: Double?]) -> (key: String, watts: Double)? {
        for key in powerKeys {
            if let watts = liveWatts(readings[key] ?? nil) {
                return (key, watts)
            }
        }
        return nil
    }

    static func canTerminate(
        ownerUID: UInt32,
        currentUID: UInt32,
        confirmedStart: TimeInterval,
        observedStart: TimeInterval
    ) -> Bool {
        guard ownerUID == currentUID else { return false }
        return abs(confirmedStart - observedStart) < 0.5
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let remain = total % 60
        if minutes == 0 { return "\(remain) s" }
        if remain == 0 { return "\(minutes) min" }
        return "\(minutes) min \(remain) s"
    }

    static func throttleSummary(slowedSeconds: TimeInterval) -> String {
        guard slowedSeconds >= 1 else {
            return LocalizedCopy.text("No thermal slowdown recorded")
        }
        return String(
            format: LocalizedCopy.text("Thermal slowdown recorded for %@"),
            durationText(slowedSeconds)
        )
    }
}

struct ProcessEnergySample: Equatable, Sendable, Codable {
    var pid: Int32
    var name: String
    var energyNanojoules: UInt64?
    var workingDirectory: String?
    var projectRoot: String?
    var measured: Bool
}

struct ProjectEnergyGroup: Equatable, Sendable, Codable, Identifiable {
    var id: String { project }
    var project: String
    var energyNanojoules: UInt64
    var processCount: Int
    var unmeasuredCount: Int
}

enum ProjectEnergyGrouping {
    static func groups(from samples: [ProcessEnergySample]) -> [ProjectEnergyGroup] {
        var buckets: [String: ProjectEnergyGroup] = [:]
        for sample in samples {
            let project = sample.projectRoot.map(CoderDiagnostics.projectName(forRoot:))
                ?? LocalizedCopy.text("Unassigned")
            var group = buckets[project] ?? ProjectEnergyGroup(
                project: project,
                energyNanojoules: 0,
                processCount: 0,
                unmeasuredCount: 0
            )
            group.processCount += 1
            if sample.measured, let energy = sample.energyNanojoules {
                group.energyNanojoules += energy
            } else {
                group.unmeasuredCount += 1
            }
            buckets[project] = group
        }
        return buckets.values.sorted {
            if $0.energyNanojoules != $1.energyNanojoules {
                return $0.energyNanojoules > $1.energyNanojoules
            }
            return $0.project < $1.project
        }
    }
}

struct ListeningPort: Equatable, Sendable, Codable, Identifiable {
    var id: String { "\(pid)-\(port)-\(startTime)-\(socketIndex)" }
    var port: Int
    var pid: Int32
    var processName: String
    var project: String?
    var startTime: TimeInterval
    var ownerUID: UInt32
    var socketIndex: Int = 0
}

struct ThrottleEpisode: Equatable, Sendable, Codable, Identifiable {
    var id: Date { startedAt }
    var startedAt: Date
    var endedAt: Date?
    var peakStateRaw: Int

    func duration(now: Date = .now) -> TimeInterval {
        max(0, (endedAt ?? now).timeIntervalSince(startedAt))
    }
}

struct BuildReplay: Equatable, Sendable, Codable, Identifiable {
    var id: Date { startedAt }
    var startedAt: Date
    var endedAt: Date?
    var processNames: [String]
    var peakCelsius: Double?
    var energyNanojoules: UInt64?
    var slowedSeconds: TimeInterval
}

struct MacFanCLIReport: Equatable, Sendable, Codable {
    var schemaVersion: Int
    var generatedAt: Date
    var cpuCelsius: Double?
    var fanRPM: Double?
    var systemWatts: Double?
    var thermalState: String
    var projects: [ProjectEnergyGroup]
    var ports: [ListeningPort]
    var throttleSummary: String
    var builds: [BuildReplay]
}

struct MacHardwareProfile: Equatable, Sendable, Codable {
    var schemaVersion: Int
    var modelIdentifier: String
    var sensors: [ProfileSensor]
    var fans: [ProfileFan]

    struct ProfileSensor: Equatable, Sendable, Codable {
        var key: String
        var name: String
    }

    struct ProfileFan: Equatable, Sendable, Codable {
        var index: Int
        var name: String
    }

    static func validate(_ profile: MacHardwareProfile) -> Bool {
        guard profile.schemaVersion == CoderDiagnostics.profileSchemaVersion else { return false }
        guard !profile.modelIdentifier.isEmpty else { return false }
        guard profile.sensors.allSatisfy({ $0.key.count == 4 && !$0.name.isEmpty }) else { return false }
        guard Set(profile.sensors.map(\.key)).count == profile.sensors.count else { return false }
        guard profile.fans.allSatisfy({ $0.index >= 0 && !$0.name.isEmpty }) else { return false }
        return true
    }
}
