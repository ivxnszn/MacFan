import Foundation

/// `ri_energy_nj` is cumulative for the life of a process. Project totals must
/// use the change between samples, otherwise a long-idle process outranks a
/// compiler that is heating the Mac right now.
struct EnergyDelta: Sendable {
    private struct Identity: Hashable, Sendable {
        let pid: Int32
        let startTime: TimeInterval
    }

    /// Longer than any normal cadence: the Mac slept, so a rate over this gap
    /// would describe the sleep instead of the work.
    static let maximumGap: TimeInterval = 60

    private var previous: [Identity: UInt64] = [:]
    private var sampledAt: Date?

    /// Returns each sample with the energy used since the previous call, and
    /// the seconds that energy covers. The first call has nothing to compare
    /// against and returns no duration.
    mutating func advance(_ samples: [ProcessEnergySample], at now: Date) -> (samples: [ProcessEnergySample], elapsed: TimeInterval?) {
        let gap = sampledAt.map { now.timeIntervalSince($0) }
        let elapsed = gap.flatMap { $0 > 0 && $0 <= Self.maximumGap ? $0 : nil }
        var next: [Identity: UInt64] = [:]
        let adjusted = samples.map { sample -> ProcessEnergySample in
            guard sample.measured, let current = sample.energyNanojoules else { return sample }
            let identity = Identity(pid: sample.pid, startTime: sample.startTime)
            next[identity] = current
            var copy = sample
            if let prior = previous[identity] {
                copy.energyNanojoules = current >= prior ? current - prior : 0
            } else if let sampledAt, sample.startTime >= sampledAt.timeIntervalSince1970 {
                // A compiler often lives for less than one sampling interval.
                // It was born after the last sample, so all of it counts.
                copy.energyNanojoules = current
            } else {
                copy.energyNanojoules = 0
            }
            return copy
        }
        previous = next
        sampledAt = now
        return (adjusted, elapsed)
    }
}
