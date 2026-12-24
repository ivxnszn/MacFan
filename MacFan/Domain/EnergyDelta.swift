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

enum CoolBurstRequest {
    static let defaultsKey = "macfan.coolBurstRequestedAt"

    static func request(now: Date = .now, defaults: UserDefaults = .standard) {
        defaults.set(now.timeIntervalSince1970, forKey: defaultsKey)
    }

    /// Accepts a request that is still fresh, then clears it so one shortcut
    /// cannot start a second burst after a relaunch.
    static func consume(now: Date = .now, defaults: UserDefaults = .standard, maxAge: TimeInterval = 30) -> Bool {
        let stamp = defaults.double(forKey: defaultsKey)
        guard stamp > 0 else { return false }
        defaults.removeObject(forKey: defaultsKey)
        return now.timeIntervalSince1970 - stamp <= maxAge
    }
}
