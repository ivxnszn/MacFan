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
        guard !detector.visibleBuilds.contains(where: { $0.startedAt > now.addingTimeInterval(-3_600) }), projects.contains(where: { $0.process == "swift-frontend" }) else { return }
        for (minutesAgo, seconds, peak) in [(47.0, 206.0, 88.0), (12.0, 94.0, 81.0)] {
            let start = now.addingTimeInterval(-minutesAgo * 60)
            for offset in stride(from: 0, through: seconds, by: 2) {
                let compiler = ProcessEnergySample(pid: 900, name: "swift-frontend", energyNanojoules: 24_000_000_000, projectRoot: "/code/mobile-app", measured: true)
                detector.observe(samples: [compiler], cpuCelsius: peak, slowedSeconds: 0, at: start.addingTimeInterval(offset))
            }
            detector.observe(samples: [], cpuCelsius: nil, slowedSeconds: 0, at: start.addingTimeInterval(seconds + BuildReplayRules.quietSpell))
        }
    }

    /// A month of work days, so the pages that look back have something to show.
    /// The same minute always gives the same value.
    func pastMonth(until now: Date) -> [TelemetrySample] {
        guard cpuCelsius != nil else { return [] }
        let calendar = Calendar.current, builds = pastBuilds(until: now)
        return stride(from: 8_639, to: 18, by: -1).compactMap { (step: Int) -> TelemetrySample? in
            let date = now.addingTimeInterval(-Double(step) * 300)
            let hour = Double(calendar.component(.hour, from: date)) + Double(calendar.component(.minute, from: date)) / 60
            let day = calendar.component(.day, from: date), isWeekend = step > 288 && calendar.isDateInWeekend(date)
            let noise = Self.noise(step), burst = Self.noise(Int(hour * 60 / 45) + day * 1_000)
            // A build is as hot here as the list of builds says.
            if let build = builds.first(where: { date > $0.startedAt.addingTimeInterval(-150) && date < ($0.endedAt ?? $0.startedAt).addingTimeInterval(150) }) {
                return reading(at: date, build.peakCelsius ?? 80, load: 0.9)
            }
            // Asleep at night, and one evening off a week.
            guard hour > 8.3, hour < (day % 5 == 0 ? 19 : 23.4), !(isWeekend && burst < 0.45), !(hour > 12.4 && hour < 13.3) else { return nil }
            let load = burst > 0.86 ? 0.75 + noise * 0.25 : burst > 0.55 ? 0.3 + noise * 0.25 : noise * 0.2
            let celsius = 41 + load * (isWeekend ? 38 : 58)
            return reading(at: date, celsius, load: load)
        }
    }

    private func reading(at date: Date, _ celsius: Double, load: Double) -> TelemetrySample {
        TelemetrySample(
            timestamp: date, hottestCelsius: celsius, cpuCelsius: celsius, gpuCelsius: nil,
            averageActualRPM: fanRPM == nil ? nil : max(0, (load - 0.2) * 6_800), averageFirmwareTargetRPM: nil,
            averageMacFanTargetRPM: nil, mode: .system, capability: capability
        )
    }

    /// Who worked in the last ninety minutes, minute by minute.
    func pastMoments(until now: Date) -> [Moment] {
        guard let cpuCelsius else { return [] }
        return (1..<90).map { ago in
            let date = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60 - Double(ago) * 60)
            let share = max(0.2, 1 - Double(ago) / 100) * (0.8 + 0.2 * Self.noise(ago))
            return Moment(
                at: date, celsius: 40 + (cpuCelsius - 40) * share, fanRPM: fanRPM.map { $0 * share }, cpuPercent: cpuPercent * share,
                gpuPercent: gpuPercent * share, memoryPercent: memoryPercent * (0.9 + share / 10), watts: watts.map { $0 * share },
                projects: projects.enumerated().map { index, project in
                    .init(name: project.name, process: project.process, watts: (watts ?? 0) * project.share * (index == ago / 30 ? 1.2 : 0.7) * share)
                }.sorted { $0.watts > $1.watts }
            )
        }
    }

    func pastBuilds(until now: Date) -> [BuildReplay] {
        guard projects.contains(where: { $0.process == "swift-frontend" }) else { return [] }
        return [(7.0, 312.0, 93.0), (26, 148, 88), (31, 96, 79), (74, 540, 97)].map { hours, seconds, peak in
            let start = now.addingTimeInterval(-hours * 3_600)
            return BuildReplay(startedAt: start, endedAt: start.addingTimeInterval(seconds), processNames: ["swift-frontend"], peakCelsius: peak, energyNanojoules: nil, slowedSeconds: peak > 95 ? 42 : 0, project: projects[0].name)
        }
    }

    private static func noise(_ seed: Int) -> Double {
        // Splitmix: neighbouring seeds give unrelated values, so no pattern shows.
        var value = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((value ^ (value >> 31)) >> 11) / Double(1 << 53)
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
