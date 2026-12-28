import SwiftUI

/// The kept trail as the columns of a small chart. The last column is the live
/// reading, so a chart and the figure beside it always agree.
extension ThermalLiveState {
    static let trailLength: TimeInterval = 90 * 60

    private var trailEnd: Date { thermalTrail.last?.timestamp ?? snapshot.timestamp }

    /// A full trail begins with its first reading, up to two samples late. Any
    /// later than that and the empty columns tell that the trail is young.
    private var trailStart: Date {
        let start = trailEnd.addingTimeInterval(-Self.trailLength)
        guard let first = thermalTrail.first?.timestamp, first.timeIntervalSince(start) <= 3 * 60 else { return start }
        return first
    }

    private var temperaturePoints: [TrailColumns.Point] {
        thermalTrail.compactMap { sample in
            sample.displayTemperatureCelsius.map { TrailColumns.Point(at: sample.timestamp, value: $0) }
        }
    }

    /// The last ninety minutes, for the large picture. The end is the live reading.
    var trail: PanoramaTrail {
        PanoramaTrail(
            samples: thermalTrail, from: trailStart, to: trailEnd, count: 270,
            maximumRPM: snapshot.fans.map(\.maximumRPM).max(), longestGap: 5 * 60, bucket: 90, live: measuredCPUCelsius
        )
    }

    /// The range chosen in History, up to now.
    var rangeTrail: PanoramaTrail {
        let end = max(history.last?.timestamp ?? snapshot.timestamp, snapshot.timestamp)
        return PanoramaTrail(
            samples: history, from: end.addingTimeInterval(-selectedRange.interval), to: end,
            count: Int(selectedRange.interval) / selectedRange.displayBucketSeconds,
            maximumRPM: snapshot.fans.map(\.maximumRPM).max(), longestGap: selectedRange.gapThreshold, bucket: TimeInterval(selectedRange.displayBucketSeconds), live: measuredCPUCelsius
        )
    }

    /// The most digits the figure of this trail can need. It leaves a margin,
    /// so nothing moves while the temperature crosses a hundred.
    func digits(in trail: PanoramaTrail, _ unit: TemperatureUnit) -> Int {
        unit.convert(max(trail.peak?.celsius ?? 0, measuredCPUCelsius ?? 0)) >= 97 ? 3 : 2
    }

    /// How fast the fans turn, from 0 when they stand still to 1.
    var fanShare: Double { snapshot.fans.averageShare }

    /// Over the last ten minutes, or since a click that asked for cooling.
    func trend(since click: TrailColumns.Point?, now: Date = .now) -> TemperatureTrend? {
        guard let click else {
            return TemperatureTrend(current: measuredCPUCelsius, trail: temperaturePoints, since: now.addingTimeInterval(-10 * 60), now: now)
        }
        return TemperatureTrend(current: measuredCPUCelsius, trail: [click], since: click.at, now: now, shortest: 15)
    }
}

/// "+4° in 10 min", or what a Cool Burst has achieved so far.
struct TrendCopy: Equatable {
    /// Nil when the temperature is steady or the trail is too short.
    let change: String?
    let remark: String

    @MainActor
    init(thermal: ThermalLiveState, control: ControlLiveState, unit: TemperatureUnit) {
        let click = control.coolBurstStart
        guard let trend = thermal.trend(since: click) else {
            (change, remark) = (nil, thermal.mood == .silent ? "" : LocalizedCopy.text("Collecting trend"))
            return
        }
        guard !trend.isSteady else {
            (change, remark) = (nil, LocalizedCopy.format("Steady · %d min", trend.minutes))
            return
        }
        let degrees = Int(abs(unit.convertDelta(trend.delta)).rounded())
        change = "\(trend.delta > 0 ? "+" : "−")\(degrees)°"
        remark = click == nil ? LocalizedCopy.format("in %d min", trend.minutes) : LocalizedCopy.text("since the click")
    }

    var text: String { [change, remark].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ") }
}
