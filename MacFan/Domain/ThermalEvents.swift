import Foundation

/// Something worth a line in History. Everything comes from recorded samples.
struct ThermalEvent: Equatable, Sendable, Identifiable {
    enum Kind: Equatable, Sendable {
        /// The CPU stayed at or above the hot threshold.
        case heat
        case build(BuildReplay)
        /// macOS slowed this Mac.
        case slowdown
    }

    let kind: Kind
    let start: Date
    let end: Date
    /// Nil when nothing measured it.
    let peak: Double?
    /// The hottest reading, or the start.
    let peakAt: Date

    var id: String {
        let name = switch kind { case .heat: "heat"; case .build: "build"; case .slowdown: "slowdown" }
        return "\(name)-\(Int(start.timeIntervalSince1970))"
    }

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

enum ThermalEvents {
    static let hot = 82.0

    /// Newest first. A spell of heat ends when the temperature has been three
    /// degrees below the threshold, or when nothing was recorded for a while.
    /// One that a build explains is told once, with the name of the build.
    static func make(
        samples: [TelemetrySample], builds: [BuildReplay], slowdowns: [ThrottleEpisode], from start: Date, to end: Date, longestGap: TimeInterval
    ) -> [ThermalEvent] {
        // A sample stands for the whole step it summarises.
        let step = longestGap / 3
        var events: [ThermalEvent] = []
        var spell: (start: Date, last: Date, peak: Double, peakAt: Date)?
        func close() {
            if let done = spell {
                events.append(ThermalEvent(kind: .heat, start: done.start, end: min(end, done.last.addingTimeInterval(step)), peak: done.peak, peakAt: done.peakAt))
            }
            spell = nil
        }
        for sample in samples where sample.timestamp >= start && sample.timestamp <= end {
            guard let celsius = sample.displayMaximumTemperatureCelsius else { continue }
            if let open = spell, sample.timestamp.timeIntervalSince(open.last) > longestGap { close() }
            if celsius >= hot {
                if var open = spell {
                    open.last = sample.timestamp
                    if celsius > open.peak { (open.peak, open.peakAt) = (celsius, sample.timestamp) }
                    spell = open
                } else {
                    spell = (sample.timestamp, sample.timestamp, celsius, sample.timestamp)
                }
            } else if celsius < hot - 3 {
                close()
            }
        }
        close()
        for build in builds where build.startedAt <= end && (build.endedAt ?? end) >= start {
            let finish = build.endedAt ?? end
            events.removeAll { event in
                guard event.kind == .heat else { return false }
                let shared = min(event.end, finish).timeIntervalSince(max(event.start, build.startedAt))
                // The ends of a spell are known to one step only.
                return shared > 0 && shared + step >= event.duration / 2 && (event.peak ?? 0) <= (build.peakCelsius ?? 0) + 1
            }
            let hottest = samples.lazy.filter { $0.timestamp >= build.startedAt && $0.timestamp <= finish && $0.timestamp >= start }
                .max { ($0.displayMaximumTemperatureCelsius ?? 0) < ($1.displayMaximumTemperatureCelsius ?? 0) }
            events.append(ThermalEvent(kind: .build(build), start: build.startedAt, end: finish, peak: build.peakCelsius, peakAt: hottest?.timestamp ?? max(start, build.startedAt)))
        }
        for episode in slowdowns where episode.startedAt <= end && (episode.endedAt ?? end) >= start {
            events.append(ThermalEvent(kind: .slowdown, start: episode.startedAt, end: episode.endedAt ?? end, peak: nil, peakAt: max(start, episode.startedAt)))
        }
        return events.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start > $1.start }
    }
}
