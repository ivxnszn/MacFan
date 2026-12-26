import Foundation

/// One host-usage reader for every visible surface. CPU and network rates are
/// deltas, so separate samplers would disagree and double the polling cost.
protocol SystemUsageSampling: Sendable {
    func sample() async -> SystemUsage
    func primedSample() async -> SystemUsage
}

extension SystemUsageSampler: SystemUsageSampling {}

actor SystemUsageScheduler: SystemUsageSampling {
    static let shared = SystemUsageScheduler(sampler: defaultSampler)

    private static var defaultSampler: any SystemUsageSampling {
        if let scenario = UITestScenario.current { return ScenarioUsageSampler(scenario: scenario) }
        return SystemUsageSampler()
    }

    private let sampler: any SystemUsageSampling
    private let reuseInterval: TimeInterval
    /// A visible surface polls about every 2 seconds. A longer gap means the
    /// next reading averages idle time and must not be reused as a fresh prime.
    private let shortDeltaLimit: TimeInterval
    private var latest: SystemUsage?
    private var latestAt: Date?
    private var latestDeltaWasShort = false
    private var hasPrimed = false
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(
        sampler: any SystemUsageSampling,
        reuseInterval: TimeInterval = 1.5,
        shortDeltaLimit: TimeInterval = 3
    ) {
        self.sampler = sampler
        self.reuseInterval = reuseInterval
        self.shortDeltaLimit = shortDeltaLimit
    }

    func sample() async -> SystemUsage {
        await exclusive {
            if let reused = reusableSample() { return reused }
            return await read(prime: false)
        }
    }

    func primedSample() async -> SystemUsage {
        await exclusive {
            if hasPrimed, latestDeltaWasShort, let reused = reusableSample() {
                return reused
            }
            return await read(prime: true)
        }
    }

    private func reusableSample() -> SystemUsage? {
        guard let latest, let latestAt, Date().timeIntervalSince(latestAt) < reuseInterval else {
            return nil
        }
        return latest
    }

    private func read(prime: Bool) async -> SystemUsage {
        let gap = latestAt.map { Date().timeIntervalSince($0) }
        let next = prime ? await sampler.primedSample() : await sampler.sample()
        latest = next
        latestAt = .now
        latestDeltaWasShort = prime || (gap.map { $0 <= shortDeltaLimit } ?? false)
        if prime { hasPrimed = true }
        return next
    }

    private func exclusive<T: Sendable>(_ body: () async -> T) async -> T {
        while busy {
            await withCheckedContinuation { waiters.append($0) }
        }
        busy = true
        defer {
            busy = false
            if !waiters.isEmpty {
                waiters.removeFirst().resume()
            }
        }
        return await body()
    }
}
