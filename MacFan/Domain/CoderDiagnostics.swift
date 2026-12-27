import Foundation

/// Portable rules for the coder diagnostics. macOS readers live outside this
/// file so Linux CI can still prove grouping, termination safety, and copy.
enum CoderDiagnostics {
    static let cliSchemaVersion = 1
    static let profileSchemaVersion = 1

    /// Compilers and build drivers only. Language runtimes such as `node` or
    /// `python` also run dev servers for days, which is not a build.
    static let buildProcessNames: Set<String> = [
        "swift-frontend", "swift-build", "swift-driver", "swiftc", "xcodebuild",
        "clang", "clang++", "gcc", "g++", "cc1", "cc1plus", "ld", "make", "ninja", "cmake",
        "cargo", "rustc", "go", "javac", "kotlinc", "gradle", "bazel", "tsc", "esbuild", "actool", "ibtool"
    ]

    static func isBuildProcess(_ name: String) -> Bool {
        let base = (name as NSString).lastPathComponent.lowercased()
        return buildProcessNames.contains(base)
    }

    /// macOS services listen on ports too (AirPlay, Handoff). They are not
    /// something the owner started, so they never count as local servers.
    static func isSystemExecutable(_ path: String) -> Bool {
        ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    /// `/Applications/Docker.app/Contents/MacOS/x` reads as `Docker`. Nested
    /// helper apps resolve to the outermost app the owner would recognize.
    static func appName(forExecutable path: String) -> String? {
        guard let component = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) else { return nil }
        let name = component.dropLast(4)
        return name.isEmpty ? nil : String(name)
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

    static func throttleSummary(slowedSeconds: TimeInterval) -> String {
        guard slowedSeconds >= 1 else {
            return LocalizedCopy.text("No thermal slowdown recorded")
        }
        return LocalizedCopy.format("Thermal slowdown recorded for %@", Readout.duration(slowedSeconds, showsSeconds: true))
    }
}

struct ProcessEnergySample: Equatable, Sendable, Codable {
    var pid: Int32
    var name: String
    /// Distinguishes a recycled process identifier from the original process.
    var startTime: TimeInterval = 0
    var energyNanojoules: UInt64?
    var projectRoot: String?
    var appName: String?
    var measured: Bool

    /// The name the owner would use: the repository, then the app, then the process.
    var owner: String {
        projectRoot.map(CoderDiagnostics.projectName(forRoot:)) ?? appName ?? name
    }
}

struct ProjectEnergyGroup: Equatable, Sendable, Codable, Identifiable {
    var id: String { project }
    var project: String
    /// The process that used the most energy in this group.
    var topProcess: String
    /// Average power since the previous sample. Nil until two samples exist.
    var watts: Double?
    var processCount: Int
    var unmeasuredCount: Int
}

enum ProjectEnergyGrouping {
    /// Below this a group is background noise, not a reason the Mac is warm.
    static let visibleWatts = 0.1

    static func groups(from samples: [ProcessEnergySample], elapsed: TimeInterval?) -> [ProjectEnergyGroup] {
        let seconds = elapsed.flatMap { $0 > 0 ? $0 : nil }
        return Dictionary(grouping: samples, by: \.owner)
            .map { owner, members in
                let measured = members.filter { $0.measured && $0.energyNanojoules != nil }
                let total = measured.reduce(0.0) { $0 + Double($1.energyNanojoules ?? 0) }
                let top = measured.max { ($0.energyNanojoules ?? 0, $1.name) < ($1.energyNanojoules ?? 0, $0.name) }
                return ProjectEnergyGroup(
                    project: owner,
                    topProcess: top?.name ?? members[0].name,
                    watts: measured.isEmpty ? nil : seconds.map { total / 1_000_000_000 / $0 },
                    processCount: members.count,
                    unmeasuredCount: members.count - measured.count
                )
            }
            .sorted {
                let left = $0.watts ?? -1, right = $1.watts ?? -1
                return left == right ? $0.project < $1.project : left > right
            }
    }

    /// What the interface lists under "who is heating this Mac".
    static func heating(_ groups: [ProjectEnergyGroup], limit: Int) -> [ProjectEnergyGroup] {
        Array(groups.filter { ($0.watts ?? 0) >= visibleWatts }.prefix(limit))
    }

    /// Of the whole Mac when its power is known, of what is listed otherwise.
    static func share(of group: ProjectEnergyGroup, among listed: [ProjectEnergyGroup], systemWatts: Double?) -> Double {
        let whole = max(systemWatts ?? 0, listed.compactMap(\.watts).reduce(0, +))
        return whole > 0 ? min(1, (group.watts ?? 0) / whole) : 0
    }
}

struct ListeningPort: Equatable, Sendable, Codable, Identifiable {
    var id: String { "\(pid)-\(port)-\(startTime)" }
    var port: Int
    var pid: Int32
    var processName: String
    var project: String?
    var startTime: TimeInterval
    var ownerUID: UInt32

    /// Databases, debuggers and remote shells do not answer a browser.
    private static let otherProtocols: Set<Int> = [22, 1433, 1521, 2375, 3306, 5005, 5432, 5672, 5900, 6379, 9229, 9230, 11211, 27017]

    var opensInBrowser: Bool { !Self.otherProtocols.contains(port) }

    /// What the owner would call this server.
    var owner: String { project ?? processName }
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

/// The document behind `macfan --json`. It holds measurements and stable
/// identifiers only: no sentence in it depends on the app language.
struct MacFanCLIReport: Equatable, Sendable, Codable {
    enum ThermalState: String, Codable, Sendable {
        case nominal, fair, serious, critical, unknown

        init(raw: Int) {
            switch raw {
            case 0: self = .nominal
            case 1: self = .fair
            case 2: self = .serious
            case 3: self = .critical
            default: self = .unknown
            }
        }
    }

    /// The app writes at least every 30 seconds while it runs.
    static let freshness: TimeInterval = 90

    var schemaVersion: Int
    var generatedAt: Date
    var cpuCelsius: Double?
    var fanRPM: Double?
    var systemWatts: Double?
    var thermalState: ThermalState
    var throttledSecondsLast24h: Double
    var projects: [ProjectEnergyGroup]
    var ports: [ListeningPort]
    var builds: [BuildReplay]

    /// An old file means the app is closed. Its temperature is history and
    /// must never be repeated as the current one.
    func isFresh(now: Date = .now) -> Bool {
        let age = now.timeIntervalSince(generatedAt)
        return age > -5 && age < Self.freshness
    }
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

    /// Reading a sensor is not free, so one model names the useful ones only.
    static let sensorLimit = 64

    /// The names somebody contributed for this Mac's model, if anyone did.
    static let ofThisMac = named(currentModel, in: Bundle.main.resourceURL?.appendingPathComponent("Profiles"))

    static func named(_ model: String, in folder: URL?) -> MacHardwareProfile? {
        guard let file = folder?.appendingPathComponent("\(model).json"),
              let data = try? Data(contentsOf: file),
              let profile = try? JSONDecoder().decode(Self.self, from: data),
              validate(profile), profile.modelIdentifier == model else { return nil }
        return profile
    }

    func sensorName(_ key: String) -> String? { sensors.first { $0.key == key }?.name }
    func fanName(_ index: Int) -> String? { fans.first { $0.index == index }?.name }

    var json: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(self)
    }

    /// Where this Mac's names are written: the page that adds the file, or the
    /// one that edits it. GitHub offers the change as a pull request.
    func contributionURL(alreadyNamed: Bool) -> URL? {
        let project = "https://github.com/ivxnszn/MacFan"
        return URL(string: alreadyNamed
            ? "\(project)/edit/main/Profiles/\(modelIdentifier).json"
            : "\(project)/new/main/Profiles?filename=\(modelIdentifier).json")
    }

    /// Such as "Mac15,6". Empty when the system does not say.
    static let currentModel: String = {
        #if canImport(Darwin)
        return String.sysctl("hw.model") ?? ""
        #else
        return ""
        #endif
    }()
}
