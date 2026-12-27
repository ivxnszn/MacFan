import Foundation

/// A series of dated readings turned into the columns of a small chart.
enum TrailColumns {
    struct Point: Equatable, Sendable {
        let at: Date
        let value: Double
    }

    /// A column that holds several readings shows the highest, so a spike never
    /// disappears. An empty column is filled in only between two readings that
    /// are close in time: sleep and lost telemetry stay holes.
    static func make(_ points: [Point], count: Int, from start: Date, to end: Date, longestGap: TimeInterval = 5 * 60) -> [Double?] {
        var columns = [Double?](repeating: nil, count: max(0, count))
        let width = end.timeIntervalSince(start) / Double(max(1, count))
        guard count > 0, width > 0 else { return columns }
        func column(_ date: Date) -> Int { min(count - 1, Int((date.timeIntervalSince(start) / width).rounded(.down))) }

        var last: Point?
        for point in points.sorted(by: { $0.at < $1.at }) where point.at >= start && point.at <= end && point.value.isFinite {
            let here = column(point.at)
            if let last, point.at.timeIntervalSince(last.at) <= longestGap {
                let between = column(last.at) + 1
                for empty in stride(from: between, to: here, by: 1) {
                    let centre = start.addingTimeInterval((Double(empty) + 0.5) * width)
                    let share = centre.timeIntervalSince(last.at) / point.at.timeIntervalSince(last.at)
                    columns[empty] = last.value + (point.value - last.value) * min(1, max(0, share))
                }
            }
            columns[here] = max(columns[here] ?? -.infinity, point.value)
            last = point
        }
        return columns
    }
}

/// How the temperature moved since a moment, measured on the kept trail.
struct TemperatureTrend: Equatable, Sendable {
    let delta: Double
    let minutes: Int
    /// The trail does not reach back to the moment that was asked for.
    let isPartial: Bool

    /// Nil until the trail covers at least one minute.
    init?(current: Double?, trail: [TrailColumns.Point], since reference: Date, now: Date) {
        guard let current else { return nil }
        let past = trail.sorted { $0.at < $1.at }
        guard let earlier = past.last(where: { $0.at <= reference }) ?? past.first else { return nil }
        let elapsed = now.timeIntervalSince(earlier.at)
        guard elapsed >= 60 else { return nil }
        delta = current - earlier.value
        minutes = max(1, Int((elapsed / 60).rounded()))
        isPartial = earlier.at > reference
    }

    /// Below this the difference is noise.
    var isSteady: Bool { abs(delta) < 1.5 }
}
