import Foundation

/// Named machine states for UI tests and design review. They exist only in a
/// process launched with `MACFAN_UI_TEST_MODE`, never read a sensor, and never
/// contact the helper.
struct UITestScenario: Sendable {
    var cpuCelsius: Double?
    /// Nil describes a Mac without fans. Zero is a stopped fan.
    var fanRPM: Double?
    var thermalStateRaw = 0
    var cpuPercent: Double
    var gpuPercent: Double
    var memoryPercent: Double
    var watts: Double?
    var projects: [(name: String, process: String, share: Double)] = []
    var ports: [(port: Int, process: String, project: String?)] = []
    var capability: ControlCapability = .helperUnavailable
    var unlocksManual = false

    static let isActive = ProcessInfo.processInfo.environment["MACFAN_UI_TEST_MODE"] == "1"
    /// Screenshots need a still picture. `Scripts/measure-footprint.sh` needs it moving.
    static let keepsStill = isActive && ProcessInfo.processInfo.environment["MACFAN_UI_TEST_MOTION"] != "1"

    static let current: UITestScenario? = isActive
        ? named(ProcessInfo.processInfo.environment["MACFAN_UI_TEST_SCENARIO"] ?? "")
        : nil

    static func named(_ name: String) -> UITestScenario {
        let servers: [(Int, String, String?)] = [
            (3000, "node", "mobile-app"), (5173, "node", "design-kit"), (5432, "postgres", nil),
            (6379, "redis-server", nil), (8080, "api", "api-server"), (9229, "node", "api-server")
        ]
        switch name {
        case "idle":
            return UITestScenario(cpuCelsius: 44, fanRPM: 0, cpuPercent: 4, gpuPercent: 2, memoryPercent: 31, watts: 6, projects: [("Music", "Music", 0.12)], ports: Array(servers.prefix(1)), capability: .ready)
        case "build":
            return UITestScenario(cpuCelsius: 76, fanRPM: 2_600, cpuPercent: 58, gpuPercent: 12, memoryPercent: 58, watts: 27, projects: [("mobile-app", "swift-frontend", 0.52), ("api-server", "node", 0.21), ("Docker", "com.docker.krun", 0.13)], ports: Array(servers.prefix(3)), capability: .ready)
        case "manual":
            var scenario = named("build")
            scenario.unlocksManual = true
            return scenario
        case "hot":
            return UITestScenario(cpuCelsius: 91, fanRPM: 5_200, cpuPercent: 83, gpuPercent: 29, memoryPercent: 74, watts: 38, projects: [("mobile-app", "swift-frontend", 0.52), ("api-server", "node", 0.21), ("Docker", "com.docker.krun", 0.13)], ports: Array(servers.prefix(4)), capability: .firmwareLimited)
        case "throttled":
            return UITestScenario(cpuCelsius: 103, fanRPM: 6_740, thermalStateRaw: 2, cpuPercent: 99, gpuPercent: 64, memoryPercent: 92, watts: 45, projects: [("mobile-app", "swift-frontend", 0.61), ("Docker", "com.docker.krun", 0.18), ("api-server", "node", 0.09)], ports: servers, capability: .ready)
        case "silent":
            return UITestScenario(cpuCelsius: nil, fanRPM: 0, cpuPercent: 18, gpuPercent: 6, memoryPercent: 40, watts: nil, ports: Array(servers.prefix(2)))
        case "fanless":
            return UITestScenario(cpuCelsius: 63, fanRPM: nil, cpuPercent: 34, gpuPercent: 20, memoryPercent: 47, watts: 12, projects: [("site", "esbuild", 0.4)], ports: [])
        default:
            return UITestScenario(cpuCelsius: 57, fanRPM: 3_100, cpuPercent: 22, gpuPercent: 8, memoryPercent: 46, watts: 14, projects: [("mobile-app", "swift-frontend", 0.4), ("Docker", "com.docker.krun", 0.2)], ports: Array(servers.prefix(3)))
        }
    }

    /// Two finished builds, replayed through the real detector.
    @MainActor
    func replayBuilds(into detector: BuildReplayDetector, now: Date = .now) {
        guard detector.visibleBuilds.isEmpty, projects.contains(where: { $0.process == "swift-frontend" }) else { return }
        for (minutesAgo, seconds, peak) in [(47.0, 206.0, 88.0), (12.0, 94.0, 81.0)] {
            let start = now.addingTimeInterval(-minutesAgo * 60)
            for offset in stride(from: 0, through: seconds, by: 2) {
                let compiler = ProcessEnergySample(pid: 900, name: "swift-frontend", energyNanojoules: 24_000_000_000, measured: true)
                detector.observe(samples: [compiler], cpuCelsius: peak, slowedSeconds: 0, at: start.addingTimeInterval(offset))
            }
            detector.observe(samples: [], cpuCelsius: nil, slowedSeconds: 0, at: start.addingTimeInterval(seconds + BuildReplayRules.quietSpell))
        }
    }

    @MainActor
    func populate(_ coder: CoderLiveState) {
        guard coder.listeningPorts.isEmpty, coder.projectEnergy.isEmpty else { return }
        coder.systemWatts = watts
        coder.projectEnergy = projects.map {
            ProjectEnergyGroup(project: $0.name, topProcess: $0.process, watts: (watts ?? 0) * $0.share, processCount: 3, unmeasuredCount: 0)
        }
        coder.listeningPorts = ports.enumerated().map { index, item in
            ListeningPort(port: item.port, pid: Int32(900 + index), processName: item.process, project: item.project, startTime: 1, ownerUID: 501)
        }
    }
}

extension MacSpecs {
    /// The Mac the scenarios describe: twelve cores, 32 GB and two fans.
    static let sample = MacSpecs(
        name: MacModelCatalog.friendlyName(model: "Mac14,10", cpuBrand: "Apple M2 Pro"),
        physicalCores: 12, logicalCores: 12, cpuPCores: 8, cpuECores: 4,
        memoryGB: 32, gpuCores: 19, maxCPUMHz: nil, l2CacheMB: 36
    )
}

/// Replaces live host readings while a UI test scenario is active, so a
/// screenshot does not depend on how busy the test machine is.
struct ScenarioUsageSampler: SystemUsageSampling {
    let scenario: UITestScenario

    func primedSample() async -> SystemUsage { await sample() }

    func sample() async -> SystemUsage {
        let total: UInt64 = 32 * 1_073_741_824
        var usage = SystemUsage(
            cpuTotalPercent: scenario.cpuPercent,
            perCorePercent: (0..<12).map { min(100, max(1, scenario.cpuPercent * (0.55 + 0.09 * Double($0 % 8)))) },
            memoryUsedBytes: UInt64(Double(total) * scenario.memoryPercent / 100),
            memoryTotalBytes: total,
            swapUsedBytes: scenario.memoryPercent > 80 ? 2_147_483_648 : 0,
            gpuPercent: scenario.gpuPercent,
            loadAverage: scenario.cpuPercent / 10,
            uptime: 93_600
        )
        usage.thermalStateRaw = scenario.thermalStateRaw
        usage.batteryPercent = 78
        usage.batteryFlowState = .discharging
        usage.batteryOnExternalPower = false
        usage.batterySampledAt = .now
        usage.batteryMinutesRemaining = 214
        usage.batteryWatts = scenario.watts
        usage.batterySignedWatts = scenario.watts.map { -$0 }
        usage.batteryHealthPercent = 94
        usage.batteryCycleCount = 132
        usage.batteryTempC = 31
        usage.diskUsedBytes = 412 * 1_000_000_000
        usage.diskTotalBytes = 994 * 1_000_000_000
        usage.networkReceivedKBps = 240
        usage.networkSentKBps = 38
        return usage
    }
}
