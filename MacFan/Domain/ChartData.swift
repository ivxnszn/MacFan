import Foundation

/// History only mutates at its live edge (append or replace the newest bucket).
/// Keeping that identity O(1) avoids walking a 30-day array on every unrelated
/// dashboard publication and every hover update.
struct ChartHistoryIdentity: Equatable {
    let count: Int
    let first: TelemetrySample?
    let last: TelemetrySample?

    init(_ history: [TelemetrySample]) {
        count = history.count
        first = history.first
        last = history.last
    }
}

struct SegmentedHistorySample: Identifiable, Equatable {
    let sample: TelemetrySample
    let segment: Int
    var id: Date { sample.id }
}

struct ChartEventMarker: Equatable {
    let timestamp: Date
    let responseSeconds: TimeInterval
}

struct ChartBandFraction: Identifiable, Equatable {
    let band: ThermalBand
    let fraction: Double
    var id: ThermalBand { band }
}

private struct ChartAxisScale {
    let lower: Double
    let upper: Double
    let step: Double
}

/// Produces conventional instrument ticks (1, 2, 2.5, 5, 10 × a power of ten)
/// instead of dividing an arbitrary domain and rounding fractional labels. The
/// returned bounds are exact multiples of the chosen step, so every gridline
/// and label represents the value it claims to show.
private func niceAxisScale(
    minimum: Double,
    maximum: Double,
    targetIntervals: Int,
    minimumStep: Double
) -> ChartAxisScale {
    let finiteMinimum = minimum.isFinite ? minimum : 0
    let finiteMaximum = maximum.isFinite ? maximum : finiteMinimum + minimumStep
    let low = min(finiteMinimum, finiteMaximum)
    let high = max(finiteMinimum, finiteMaximum)
    let span = max(high - low, minimumStep)
    let rawStep = max(span / Double(max(targetIntervals, 1)), minimumStep)
    let magnitude = pow(10, Foundation.floor(log10(rawStep)))
    let fraction = rawStep / magnitude
    let niceFraction: Double
    switch fraction {
    case ...1: niceFraction = 1
    case ...2: niceFraction = 2
    case ...2.5: niceFraction = 2.5
    case ...5: niceFraction = 5
    default: niceFraction = 10
    }
    let step = max(minimumStep, niceFraction * magnitude)
    let lower = Foundation.floor(low / step) * step
    var upper = Foundation.ceil(high / step) * step
    if upper <= lower { upper = lower + step }
    return ChartAxisScale(lower: lower, upper: upper, step: step)
}

private func niceTemperatureScale(
    minimumCelsius: Double,
    maximumCelsius: Double,
    unit: TemperatureUnit
) -> ChartAxisScale {
    let displayMinimum = unit.convert(minimumCelsius)
    let displayMaximum = unit.convert(maximumCelsius)
    let displayScale = niceAxisScale(
        minimum: displayMinimum,
        maximum: displayMaximum,
        targetIntervals: 6,
        minimumStep: unit == .celsius ? 5 : 10
    )
    guard unit == .fahrenheit else { return displayScale }
    return ChartAxisScale(
        lower: (displayScale.lower - 32) * 5 / 9,
        upper: (displayScale.upper - 32) * 5 / 9,
        step: displayScale.step * 5 / 9
    )
}

private func chartAxisTicks(lower: Double, upper: Double, step: Double) -> [Double] {
    guard lower.isFinite, upper.isFinite, step.isFinite, step > 0, upper > lower else { return [] }
    let intervalCount = min(max(Int(((upper - lower) / step).rounded()), 1), 12)
    return (0...intervalCount).map { lower + Double($0) * step }
}

struct ChartData: Equatable {
    let renderToken = UUID()
    var samples: [SegmentedHistorySample] = []
    var highestTemperature: Double?
    var lowestTemperature: Double?
    var averageTemperature: Double?
    var hasTemperatureBand = false
    var peakSample: TelemetrySample?
    var temperatureFloor: Double = 20
    var temperatureCeiling: Double = 80
    var temperatureTickStep: Double = 10
    var rpmCeiling: Double = 1_000
    var rpmTickStep: Double = 250
    var hasMacFanTargets = false
    var hasFirmwareTargets = false
    var domainStart = Date.now.addingTimeInterval(-HistoryRange.day.interval)
    var domainEnd = Date.now
    var usesCalendarDates = false
    var inspectionTolerance: TimeInterval = 30
    var recordedCoverageSeconds: TimeInterval = 0
    var coverageFraction: Double = 0
    var eventMarkers: [ChartEventMarker] = []
    var distributionBins: [ChartBandFraction] = []

    static let empty = ChartData()

    var temperatureTicks: [Double] {
        chartAxisTicks(lower: temperatureFloor, upper: temperatureCeiling, step: temperatureTickStep)
    }

    var rpmTicks: [Double] {
        chartAxisTicks(lower: 0, upper: rpmCeiling, step: rpmTickStep)
    }

    func axisLabel(for date: Date) -> String {
        usesCalendarDates
            ? date.formatted(Date.FormatStyle.dateTime.month(.abbreviated).day().locale(LocalizedCopy.locale))
            : Readout.time(date)
    }

    var coverageLabel: String {
        guard recordedCoverageSeconds > 0 else { return LocalizedCopy.text("Collecting recorded coverage") }
        let percent = Int((coverageFraction * 100).rounded())
        return LocalizedCopy.format("%d%% recorded · %@", percent, Readout.duration(recordedCoverageSeconds))
    }

    var distributionSummary: String {
        guard !distributionBins.isEmpty else { return LocalizedCopy.text("Thermal distribution unavailable") }
        return distributionBins
            .map { LocalizedCopy.format("%@ %d percent", $0.band.label, Int(($0.fraction * 100).rounded())) }
            .joined(separator: ", ")
    }

    static func make(
        history: [TelemetrySample],
        range: HistoryRange,
        hardwareMaximumRPM: Double,
        temperatureUnit: TemperatureUnit = .celsius
    ) -> ChartData {
        var result = ChartData()
        let gap = range.gapThreshold
        var segment = 0
        var previous: Date?
        var breaksTemperatureSeries = false
        result.samples = history.map { sample in
            if let previous, sample.timestamp.timeIntervalSince(previous) > gap { segment += 1 }
            if sample.displayTemperatureCelsius == nil {
                breaksTemperatureSeries = true
            } else if breaksTemperatureSeries {
                segment += 1
                breaksTemperatureSeries = false
            }
            previous = sample.timestamp
            return SegmentedHistorySample(sample: sample, segment: segment)
        }

        func observedDuration(at index: Int) -> TimeInterval {
            if let exact = history[index].recordedCoverageSeconds { return max(0, exact) }
            guard index + 1 < history.count else { return 0 }
            let inferred = history[index + 1].timestamp.timeIntervalSince(history[index].timestamp)
            return inferred > 0 && inferred <= gap ? inferred : 0
        }

        let temperatures = history.compactMap(\.displayTemperatureCelsius)
        result.highestTemperature = history.compactMap(\.displayMaximumTemperatureCelsius).max()
        result.lowestTemperature = history.compactMap(\.displayMinimumTemperatureCelsius).min()

        var weightedTemperature = 0.0
        var temperatureWeight = 0.0
        var coverage = 0.0
        for (index, sample) in history.enumerated() {
            let duration = observedDuration(at: index)
            coverage += duration
            if let temperature = sample.displayTemperatureCelsius, duration > 0 {
                weightedTemperature += temperature * duration
                temperatureWeight += duration
            }
        }
        result.recordedCoverageSeconds = min(coverage, range.interval)
        result.coverageFraction = range.interval > 0 ? min(result.recordedCoverageSeconds / range.interval, 1) : 0
        result.averageTemperature = temperatureWeight > 0
            ? weightedTemperature / temperatureWeight
            : (temperatures.isEmpty ? nil : temperatures.reduce(0, +) / Double(temperatures.count))

        if let match = InsightsEngine.fanResponseMatch(history: history, hardwareMaximumRPM: hardwareMaximumRPM) {
            result.eventMarkers = [ChartEventMarker(timestamp: match.start.timestamp, responseSeconds: match.seconds)]
        }

        var bandDurations: [ThermalBand: TimeInterval] = [:]
        for (index, sample) in history.enumerated() {
            if let exact = sample.thermalBandDurations {
                for (band, duration) in exact where band != .muted && duration > 0 {
                    bandDurations[band, default: 0] += duration
                }
            } else if let temperature = sample.displayTemperatureCelsius {
                let duration = observedDuration(at: index)
                if duration > 0 {
                    bandDurations[ThermalPalette.band(for: temperature), default: 0] += duration
                }
            }
        }
        let totalBandDuration = bandDurations.values.reduce(0, +)
        if totalBandDuration > 0 {
            result.distributionBins = [ThermalBand.cool, .indigo, .violet, .amber, .hot].compactMap { band in
                let fraction = (bandDurations[band] ?? 0) / totalBandDuration
                return fraction > 0 ? ChartBandFraction(band: band, fraction: fraction) : nil
            }
        }

        result.hasTemperatureBand = history.contains { sample in
            guard let low = sample.displayMinimumTemperatureCelsius,
                  let high = sample.displayMaximumTemperatureCelsius else { return false }
            return high - low >= 0.1
        }
        result.peakSample = history.max {
            ($0.displayMaximumTemperatureCelsius ?? -.infinity) < ($1.displayMaximumTemperatureCelsius ?? -.infinity)
        }
        let low = result.lowestTemperature ?? 30
        let peak = result.highestTemperature ?? 75
        let temperatureScale = niceTemperatureScale(
            minimumCelsius: low - 6,
            maximumCelsius: peak + 6,
            unit: temperatureUnit
        )
        result.temperatureFloor = temperatureScale.lower
        result.temperatureCeiling = temperatureScale.upper
        result.temperatureTickStep = temperatureScale.step

        let reportedRPMCeiling = max(
            history.compactMap(\.averageActualRPM).max() ?? 0,
            history.compactMap(\.averageFirmwareTargetRPM).max() ?? 0,
            history.compactMap(\.averageMacFanTargetRPM).max() ?? 0,
            hardwareMaximumRPM,
            1_000
        ) * 1.05
        let rpmScale = niceAxisScale(
            minimum: 0,
            maximum: reportedRPMCeiling,
            targetIntervals: 4,
            minimumStep: 250
        )
        result.rpmCeiling = rpmScale.upper
        result.rpmTickStep = rpmScale.step
        result.hasMacFanTargets = history.contains { $0.averageMacFanTargetRPM != nil }
        result.hasFirmwareTargets = history.contains { $0.averageFirmwareTargetRPM != nil }
        let now = Date.now
        result.domainEnd = max(history.last?.timestamp ?? now, now)
        result.domainStart = result.domainEnd.addingTimeInterval(-range.interval)
        result.usesCalendarDates = range == .week || range == .month
        result.inspectionTolerance = max(TimeInterval(range.displayBucketSeconds) * 1.25, 15)
        return result
    }
}
