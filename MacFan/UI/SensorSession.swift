import Foundation
import Observation

struct SensorTrailPoint: Identifiable, Equatable, Sendable {
    let timestamp: Date
    let celsius: Double
    var id: Date { timestamp }
}

struct SensorTrail: Equatable, Sendable {
    private(set) var points: [SensorTrailPoint] = []
    static let capacity = 180

    var values: [Double] { points.map(\.celsius) }
    var delta: Double? {
        guard points.count > 3, let first = points.first, let last = points.last else { return nil }
        return last.celsius - first.celsius
    }
    var duration: TimeInterval {
        guard let first = points.first, let last = points.last else { return 0 }
        return max(0, last.timestamp.timeIntervalSince(first.timestamp))
    }

    mutating func append(_ value: Double, at timestamp: Date) {
        guard value.isFinite else { return }
        if points.last?.timestamp == timestamp {
            points[points.count - 1] = SensorTrailPoint(timestamp: timestamp, celsius: value)
        } else {
            points.append(SensorTrailPoint(timestamp: timestamp, celsius: value))
        }
        if points.count > Self.capacity { points.removeFirst(points.count - Self.capacity) }
    }
}

/// Owned by AppModel so session min/avg/max and timestamped trails survive tab
/// switches and dashboard closes. Data remains in memory and resets only when
/// the MacFan process quits.
@MainActor
@Observable
final class SensorSessionModel {
    private(set) var readings: [SensorReading] = []
    private(set) var stats: [String: SensorSessionStats] = [:]
    private(set) var trails: [String: SensorTrail] = [:]
    private(set) var timestamp: Date?

    func observe(_ sensors: [SensorReading], at timestamp: Date) {
        // A SwiftUI surface reopening can present the current snapshot again.
        // Only telemetry ticks with a newer timestamp contribute to statistics.
        guard self.timestamp.map({ timestamp > $0 }) ?? true else { return }
        var nextStats = stats
        var nextTrails = trails
        for sensor in sensors {
            if var stat = nextStats[sensor.key] {
                stat.observe(sensor.celsius)
                nextStats[sensor.key] = stat
            } else {
                nextStats[sensor.key] = SensorSessionStats(first: sensor.celsius)
            }
            var trail = nextTrails[sensor.key] ?? SensorTrail()
            trail.append(sensor.celsius, at: timestamp)
            nextTrails[sensor.key] = trail
        }
        readings = sensors.sorted { $0.key < $1.key }
        stats = nextStats
        trails = nextTrails
        self.timestamp = timestamp
    }
}
