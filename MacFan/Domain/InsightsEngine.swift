import Foundation

/// What the 24-hour recap concludes, with the measurement behind it.
enum RecapAdvice: Equatable, Sendable {
    case slowFans(TimeInterval)
    case longHeat(TimeInterval)
    case mostlyCool(Double)
}

struct FanResponseMatch: Equatable, Sendable {
    let start: TelemetrySample
    let response: TelemetrySample

    var seconds: TimeInterval {
        max(0, response.timestamp.timeIntervalSince(start.timestamp))
    }
}

/// Derives human-readable findings from recorded telemetry. Every statement is
/// grounded in samples the app actually stored — nothing is extrapolated.
enum InsightsEngine {
    static let hotThresholdCelsius: Double = 80

    /// Longest dwell inferred when a legacy sample has no exact coverage.
    /// Current history rows carry successor-confirmed coverage; this cap keeps
    /// old data from turning sleep or an outage into a thermal claim.
    private static let dwellCap: TimeInterval = 30

    /// Seconds spent at or above the threshold, using per-sample dwell capped
    /// so history gaps are never counted.
    static func secondsAbove(
        _ threshold: Double,
        history: [TelemetrySample],
        now: Date
    ) -> TimeInterval {
        var total: TimeInterval = 0
        for (index, sample) in history.enumerated() {
            if abs(threshold - ThermalPalette.amberMinimum) < 0.001,
               let durations = sample.thermalBandDurations {
                total += max(0, durations[.amber] ?? 0) + max(0, durations[.hot] ?? 0)
                continue
            }
            let hot = (sample.displayMaximumTemperatureCelsius ?? -.infinity) >= threshold
            guard hot else { continue }
            total += observedDwell(for: sample, at: index, history: history, now: now)
        }
        return total
    }

    /// Delay between the first sample crossing the hot threshold and the first
    /// subsequent sample with fans at ≥90% of the hardware maximum.
    static func fanResponseSeconds(
        history: [TelemetrySample],
        hardwareMaximumRPM: Double
    ) -> TimeInterval? {
        fanResponseMatch(history: history, hardwareMaximumRPM: hardwareMaximumRPM)?.seconds
    }

    /// Matches a near-maximum fan event only to the same, recent heat episode.
    /// A cooldown, telemetry gap, or five-minute timeout ends the episode so a
    /// later unrelated fan event can never be described as its response.
    static func fanResponseMatch(
        history: [TelemetrySample],
        hardwareMaximumRPM: Double,
        thresholdCelsius: Double = hotThresholdCelsius,
        responseWindow: TimeInterval = 5 * 60
    ) -> FanResponseMatch? {
        guard hardwareMaximumRPM > 0, responseWindow > 0 else { return nil }
        let ordered = history.sorted { $0.timestamp < $1.timestamp }
        let shortDeltas = zip(ordered, ordered.dropFirst())
            .map { pair in pair.1.timestamp.timeIntervalSince(pair.0.timestamp) }
            .filter { $0 > 0 && $0 <= responseWindow }
            .sorted()
        let typicalDelta = shortDeltas.isEmpty ? responseWindow : shortDeltas[shortDeltas.count / 2]
        let maximumObservationGap = min(responseWindow, max(30, typicalDelta * 3))

        var start: TelemetrySample?
        var previous: TelemetrySample?
        var waitForCooldown = false
        for sample in ordered {
            if let previous,
               sample.timestamp.timeIntervalSince(previous.timestamp) > maximumObservationGap {
                start = nil
                waitForCooldown = false
            }

            let temperature = sample.displayMaximumTemperatureCelsius ?? -.infinity
            if temperature < thresholdCelsius - 5 {
                start = nil
                waitForCooldown = false
            }
            if let activeStart = start,
               sample.timestamp.timeIntervalSince(activeStart.timestamp) > responseWindow {
                start = nil
                waitForCooldown = true
            }
            if start == nil, !waitForCooldown, temperature >= thresholdCelsius {
                start = sample
            }

            if let start,
               sample.timestamp.timeIntervalSince(start.timestamp) <= responseWindow,
               let rpm = sample.maxRPM ?? sample.averageActualRPM,
               rpm >= hardwareMaximumRPM * 0.9 {
                return FanResponseMatch(start: start, response: sample)
            }
            previous = sample
        }
        return nil
    }

    private static func observedDwell(
        for sample: TelemetrySample,
        at index: Int,
        history: [TelemetrySample],
        now: Date
    ) -> TimeInterval {
        if let coverage = sample.recordedCoverageSeconds { return max(0, coverage) }
        let next = index + 1 < history.count ? history[index + 1].timestamp : now
        return min(max(next.timeIntervalSince(sample.timestamp), 0), dwellCap)
    }

    // MARK: - Recap figures

    /// How much time the samples stand for. Sleep and outages count for nothing.
    static func recordedSeconds(history: [TelemetrySample], now: Date) -> TimeInterval {
        history.enumerated().reduce(0) { $0 + observedDwell(for: $1.element, at: $1.offset, history: history, now: now) }
    }

    /// Coverage-weighted average temperature from recorded samples. Uses display CPU temp.
    static func averageTemperature(history: [TelemetrySample]) -> Double? {
        var weightedSum: Double = 0
        var totalCoverage: TimeInterval = 0
        for (index, sample) in history.enumerated() {
            guard let temp = sample.displayTemperatureCelsius else { continue }
            let cov = sample.recordedCoverageSeconds ?? observedDwell(for: sample, at: index, history: history, now: .now)
            guard cov > 0 else { continue }
            weightedSum += temp * cov
            totalCoverage += cov
        }
        guard totalCoverage > 0 else { return nil }
        return weightedSum / totalCoverage
    }

    /// Fraction of recorded time spent in each thermal band. Prefers exact bandDurations when present.
    static func bandDistribution(history: [TelemetrySample]) -> [ThermalBand: Double] {
        var totals: [ThermalBand: TimeInterval] = [:]
        var total: TimeInterval = 0
        for (index, sample) in history.enumerated() {
            if let bandDurs = sample.thermalBandDurations {
                for (band, dur) in bandDurs {
                    totals[band, default: 0] += max(0, dur)
                    total += max(0, dur)
                }
            } else if let temp = sample.displayTemperatureCelsius {
                let cov = sample.recordedCoverageSeconds ?? observedDwell(for: sample, at: index, history: history, now: .now)
                guard cov > 0 else { continue }
                let band = ThermalPalette.band(for: temp)
                totals[band, default: 0] += cov
                total += cov
            }
        }
        guard total > 0 else { return [:] }
        return totals.mapValues { $0 / total }
    }

    /// Share of the recorded time spent below `ThermalPalette.violetMinimum`.
    static func coolShare(history: [TelemetrySample]) -> Double? {
        let shares = bandDistribution(history: history)
        guard !shares.isEmpty else { return nil }
        return min(1, (shares[.cool] ?? 0) + (shares[.indigo] ?? 0))
    }

    /// The one sentence worth reading in the recap. Nothing is said when no
    /// measurement supports it: a Mac that got hot without its fans reaching
    /// full speed is normal and is not a fault to report.
    static func recapAdvice(history: [TelemetrySample], hardwareMaximumRPM: Double?, now: Date) -> RecapAdvice? {
        // Between two buckets of five minutes every answer looks slow.
        let steps = zip(history, history.dropFirst()).map { $1.timestamp.timeIntervalSince($0.timestamp) }.sorted()
        if let hardwareMaximumRPM, let step = steps.isEmpty ? nil : steps[steps.count / 2], step <= 60,
           let delay = fanResponseSeconds(history: history, hardwareMaximumRPM: hardwareMaximumRPM),
           delay > 180 {
            return .slowFans(delay)
        }
        let hot = secondsAbove(hotThresholdCelsius, history: history, now: now)
        if hot >= 1_800 { return .longHeat(hot) }
        if let share = coolShare(history: history), share >= 0.75 { return .mostlyCool(share) }
        return nil
    }
}
