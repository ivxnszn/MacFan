import Foundation

/// `ri_energy_nj` is cumulative for the life of a process. Project totals must
/// use the change between samples, otherwise a long-idle process outranks a
/// compiler that is heating the Mac right now.
enum EnergyDelta {
    static func apply(
        samples: [ProcessEnergySample],
        previous: inout [Int32: UInt64]
    ) -> [ProcessEnergySample] {
        var next: [Int32: UInt64] = [:]
        let adjusted = samples.map { sample -> ProcessEnergySample in
            guard sample.measured, let current = sample.energyNanojoules else { return sample }
            next[sample.pid] = current
            var copy = sample
            if let prior = previous[sample.pid], current >= prior {
                copy.energyNanojoules = current - prior
            } else {
                copy.energyNanojoules = 0
            }
            return copy
        }
        previous = next
        return adjusted
    }
}
