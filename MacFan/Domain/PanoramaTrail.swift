import Foundation

/// What the large picture shows: a stretch of time, cut into the columns of the
/// picture. It answers the pointer: which moment is under it, and how hot it was.
struct PanoramaTrail: Equatable, Sendable {
    var start: Date
    var end: Date
    var celsius: [Double?]
    /// Speed of the fans, from 0 to 1.
    var fans: [Double?]
    /// The end is now, so the last column is the live reading.
    var isLive: Bool
    /// How much time one recorded reading stands for, or 0 when unknown.
    var bucket: TimeInterval = 0

    var count: Int { celsius.count }
    var columnLength: TimeInterval { end.timeIntervalSince(start) / Double(max(1, count)) }

    static let empty = PanoramaTrail(start: .distantPast, end: .distantPast, celsius: [], fans: [], isLive: false)

    /// The middle of a column.
    func date(at column: Int) -> Date { start.addingTimeInterval((Double(column) + 0.5) * columnLength) }

    /// The time behind the reading of a column. Buckets begin at round times and
    /// columns do not, so this is the bucket that the column has reached.
    func span(of column: Int) -> Range<Date> {
        let first = start.addingTimeInterval(Double(column) * columnLength), last = first.addingTimeInterval(columnLength)
        guard bucket > 0, bucket >= columnLength * 0.9 else { return first..<max(first, last) }
        let from = ((last.timeIntervalSince1970 - 0.001) / bucket).rounded(.down) * bucket
        return Date(timeIntervalSince1970: from)..<Date(timeIntervalSince1970: from + bucket)
    }

    func fan(at column: Int) -> Double? { fans.indices.contains(column) ? fans[column] : nil }

    func column(at date: Date) -> Int? {
        guard count > 0, columnLength > 0, date >= start, date <= end.addingTimeInterval(columnLength) else { return nil }
        return min(count - 1, max(0, Int(date.timeIntervalSince(start) / columnLength)))
    }

    /// The nearest column with a reading, no further than a few columns away.
    func recorded(near column: Int, within reach: Int = 4) -> Int? {
        for distance in 0...reach {
            for candidate in [column - distance, column + distance] where celsius.indices.contains(candidate) && celsius[candidate] != nil {
                return candidate
            }
        }
        return nil
    }

    /// The next column with a reading in one direction.
    func step(from column: Int, by step: Int) -> Int? {
        var next = column + step
        while celsius.indices.contains(next) {
            if celsius[next] != nil { return next }
            next += step > 0 ? 1 : -1
        }
        return nil
    }

    var peak: (column: Int, celsius: Double)? {
        celsius.enumerated().compactMap { index, value in value.map { (index, $0) } }.max { $0.1 < $1.1 }
    }

    /// Dated samples of a range. The column keeps the maximum of what it holds.
    init(samples: [TelemetrySample], from start: Date, to end: Date, count: Int, maximumRPM: Double?, longestGap: TimeInterval, bucket: TimeInterval = 0, live: Double?) {
        self.start = start
        self.bucket = bucket
        self.end = end
        var celsius = TrailColumns.make(
            samples.compactMap { sample in sample.displayMaximumTemperatureCelsius.map { .init(at: sample.timestamp, value: $0) } },
            count: count, from: start, to: end, longestGap: longestGap
        )
        if let live, !celsius.isEmpty { celsius[celsius.count - 1] = live }
        self.celsius = celsius
        fans = maximumRPM.map { maximum in
            guard maximum > 0 else { return [] }
            return TrailColumns.make(
                samples.compactMap { sample in sample.averageActualRPM.map { .init(at: sample.timestamp, value: $0 / maximum) } },
                count: count, from: start, to: end, longestGap: longestGap
            )
        } ?? []
        isLive = live != nil
    }

    init(start: Date, end: Date, celsius: [Double?], fans: [Double?], isLive: Bool, bucket: TimeInterval = 0) {
        (self.start, self.end, self.celsius, self.fans, self.isLive, self.bucket) = (start, end, celsius, fans, isLive, bucket)
    }
}
