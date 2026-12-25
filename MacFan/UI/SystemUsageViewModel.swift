import Foundation

struct SystemUsagePoint: Identifiable, Equatable {
    let timestamp: Date
    let cpu: Double
    let memory: Double
    let gpu: Double?
    let networkDown: Double?
    let networkUp: Double?
    /// Download and upload together, in KB/s.
    var network: Double? {
        guard let networkDown, let networkUp else { return nil }
        return networkDown + networkUp
    }
    var id: Date { timestamp }
}

struct BatterySessionPoint: Identifiable, Equatable {
    let timestamp: Date
    let percent: Double
    let signedWatts: Double?
    let flowState: BatteryFlowState
    let temperatureCelsius: Double?
    var id: Date { timestamp }
}

enum BatterySessionRules {
    /// A visible-session trend must never draw across a hidden-window gap or
    /// across a change in energy direction. Both would create a convincing but
    /// false slope/rate in the chart.
    static func shouldStartNewSegment(
        previous: BatterySessionPoint?,
        next: BatterySessionPoint,
        maximumGap: TimeInterval = 15
    ) -> Bool {
        guard let previous else { return false }
        let gap = next.timestamp.timeIntervalSince(previous.timestamp)
        return gap <= 0 || gap > maximumGap || previous.flowState != next.flowState
    }
}

private struct SystemUsagePresentation: Equatable {
    var usage: SystemUsage?
    var history: [SystemUsagePoint]
    var cpuSpark: [Double]
    var memorySpark: [Double]
    var gpuSpark: [Double]
    var batterySpark: [Double]
    var batteryHistory: [BatterySessionPoint]

    static let empty = Self(usage: nil, history: [], cpuSpark: [], memorySpark: [], gpuSpark: [], batterySpark: [], batteryHistory: [])
}

/// The live host counters of the dashboard. The dashboard runs the only loop;
/// every card and page reads this one session.
@MainActor
final class SystemUsageViewModel: ObservableObject {
    @Published private var presentation = SystemUsagePresentation.empty
    private let sampler: any SystemUsageSampling
    private var runGeneration: UInt = 0

    init(sampler: any SystemUsageSampling = SystemUsageScheduler.shared) {
        self.sampler = sampler
    }

    var usage: SystemUsage? { presentation.usage }
    var history: [SystemUsagePoint] { presentation.history }
    var cpuSpark: [Double] { presentation.cpuSpark }
    var memorySpark: [Double] { presentation.memorySpark }
    var gpuSpark: [Double] { presentation.gpuSpark }
    var batterySpark: [Double] { presentation.batterySpark }
    var batteryHistory: [BatterySessionPoint] { presentation.batteryHistory }

    func run(pollEvery interval: Duration = .seconds(2)) async {
        // The newest call owns the session, so closing and reopening the
        // dashboard quickly never leaves two loops publishing.
        runGeneration &+= 1
        let generation = runGeneration

        // A 160 ms prime is short enough to feel immediate and avoids a false
        // first frame that says 0% CPU and 0 detected cores.
        let first = await sampler.primedSample()
        guard !Task.isCancelled, generation == runGeneration else { return }
        publish(first)
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled, generation == runGeneration else { return }
            let next = await sampler.sample()
            guard !Task.isCancelled, generation == runGeneration else { return }
            publish(next)
        }
    }

    private func publish(_ next: SystemUsage) {
        var history = presentation.history
        var cpuSpark = presentation.cpuSpark
        var memorySpark = presentation.memorySpark
        var gpuSpark = presentation.gpuSpark
        var batterySpark = presentation.batterySpark
        var batteryHistory = presentation.batteryHistory
        let point = SystemUsagePoint(
            timestamp: .now,
            cpu: next.cpuTotalPercent,
            memory: next.memoryPercent,
            gpu: next.gpuPercent,
            networkDown: next.networkReceivedKBps,
            networkUp: next.networkSentKBps
        )
        history.append(point)
        if history.count > 90 { history.removeFirst(history.count - 90) }
        cpuSpark.append(next.cpuTotalPercent)
        memorySpark.append(next.memoryPercent)
        if let gpu = next.gpuPercent { gpuSpark.append(gpu) }
        if let bp = next.batteryPercent,
           let sampledAt = next.batterySampledAt,
           presentation.batteryHistory.last?.timestamp != sampledAt {
            let batteryPoint = BatterySessionPoint(
                timestamp: sampledAt,
                percent: bp,
                signedWatts: next.batterySignedWatts,
                flowState: next.batteryFlowState,
                temperatureCelsius: next.batteryTempC
            )
            if BatterySessionRules.shouldStartNewSegment(previous: batteryHistory.last, next: batteryPoint) {
                batteryHistory.removeAll(keepingCapacity: true)
                batterySpark.removeAll(keepingCapacity: true)
            }
            batterySpark.append(bp)
            batteryHistory.append(batteryPoint)
        }
        if cpuSpark.count > 90 { cpuSpark.removeFirst(cpuSpark.count - 90) }
        if memorySpark.count > 90 { memorySpark.removeFirst(memorySpark.count - 90) }
        if gpuSpark.count > 90 { gpuSpark.removeFirst(gpuSpark.count - 90) }
        if batterySpark.count > 90 { batterySpark.removeFirst(batterySpark.count - 90) }
        if batteryHistory.count > 360 { batteryHistory.removeFirst(batteryHistory.count - 360) }
        let displayedUsage = presentation.usage.flatMap { presentationEquivalent($0, next) ? $0 : nil } ?? next
        presentation = SystemUsagePresentation(
            usage: displayedUsage,
            history: history,
            cpuSpark: cpuSpark,
            memorySpark: memorySpark,
            gpuSpark: gpuSpark,
            batterySpark: batterySpark,
            batteryHistory: batteryHistory
        )
    }

    private func presentationEquivalent(_ lhs: SystemUsage, _ rhs: SystemUsage) -> Bool {
        func bucket(_ value: Double, step: Double) -> Int { Int((value / step).rounded()) }
        return bucket(lhs.cpuTotalPercent, step: 0.5) == bucket(rhs.cpuTotalPercent, step: 0.5)
            && lhs.perCorePercent.map { bucket($0, step: 1) } == rhs.perCorePercent.map { bucket($0, step: 1) }
            && bucket(lhs.memoryPercent, step: 0.2) == bucket(rhs.memoryPercent, step: 0.2)
            && bucket(lhs.gpuPercent ?? -1, step: 0.5) == bucket(rhs.gpuPercent ?? -1, step: 0.5)
            && lhs.swapUsedBytes / 16_777_216 == rhs.swapUsedBytes / 16_777_216
            && lhs.thermalStateRaw == rhs.thermalStateRaw
            && Int(lhs.batteryPercent ?? -1) == Int(rhs.batteryPercent ?? -1)
            && lhs.batteryCharging == rhs.batteryCharging
            && lhs.batteryFlowState == rhs.batteryFlowState
            && lhs.batteryOnExternalPower == rhs.batteryOnExternalPower
            && lhs.batterySampledAt == rhs.batterySampledAt
            && bucket(lhs.batteryWatts ?? -1, step: 0.5) == bucket(rhs.batteryWatts ?? -1, step: 0.5)
            && bucket(lhs.batterySignedWatts ?? -999, step: 0.5) == bucket(rhs.batterySignedWatts ?? -999, step: 0.5)
            && bucket(lhs.batteryHealthPercent ?? -1, step: 0.5) == bucket(rhs.batteryHealthPercent ?? -1, step: 0.5)
            && lhs.batteryCycleCount == rhs.batteryCycleCount
            && bucket(lhs.batteryAdapterWatts ?? -1, step: 1) == bucket(rhs.batteryAdapterWatts ?? -1, step: 1)
            && bucket(lhs.batteryTempC ?? -99, step: 0.5) == bucket(rhs.batteryTempC ?? -99, step: 0.5)
            && bucket(lhs.batteryCurrentMA ?? -99999, step: 50) == bucket(rhs.batteryCurrentMA ?? -99999, step: 50)
            && bucket(lhs.batteryVoltageMV ?? -1, step: 50) == bucket(rhs.batteryVoltageMV ?? -1, step: 50)
            && lhs.diskUsedBytes / 268_435_456 == rhs.diskUsedBytes / 268_435_456
            && bucket(lhs.networkReceivedKBps ?? -1, step: 1) == bucket(rhs.networkReceivedKBps ?? -1, step: 1)
            && bucket(lhs.networkSentKBps ?? -1, step: 1) == bucket(rhs.networkSentKBps ?? -1, step: 1)
            && Int(lhs.uptime / 60) == Int(rhs.uptime / 60)
    }
}
