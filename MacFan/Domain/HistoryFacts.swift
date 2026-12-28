import Foundation

/// What a stretch of history says at a glance. Every number comes from recorded
/// samples; time nobody recorded counts for nothing.
struct HistoryFacts: Equatable, Sendable {
    /// The line above which a Mac is under real load.
    static let warm = InsightsEngine.hotThresholdCelsius
    /// Below this much recorded time an average would only be noise.
    static let enough: TimeInterval = 10 * 60

    struct Peak: Equatable, Sendable {
        var at: Date
        var celsius: Double
    }

    var peak: Peak?
    var average: Double?
    /// Share of the recorded time under `ThermalPalette.violetMinimum`, from 0 to 1.
    var coolShare: Double?
    var warmSeconds: TimeInterval = 0
    var slowedSeconds: TimeInterval = 0
    /// When MacFan, and not macOS, decided the speed of the fans.
    var controlled: [ClosedRange<Date>] = []
    /// Newest first.
    var events: [ThermalEvent] = []
    /// How much time was really recorded. Everything above speaks only of it.
    var recordedSeconds: TimeInterval = 0
    var advice: RecapAdvice?

    static let empty = HistoryFacts()

    static func make(
        samples: [TelemetrySample], builds: [BuildReplay], slowdowns: [ThrottleEpisode],
        from start: Date, to end: Date, longestGap: TimeInterval, hardwareMaximumRPM: Double?
    ) -> HistoryFacts {
        let inside = samples.filter { $0.timestamp >= start && $0.timestamp <= end }
        var facts = HistoryFacts()
        facts.events = ThermalEvents.make(samples: inside, builds: builds, slowdowns: slowdowns, from: start, to: end, longestGap: longestGap)
        facts.slowedSeconds = slowdowns.reduce(0) { total, episode in
            total + max(0, min(end, episode.endedAt ?? end).timeIntervalSince(max(start, episode.startedAt)))
        }
        facts.controlled = spans(of: inside, longestGap: longestGap) { $0.mode != .system }
        for sample in inside {
            guard let celsius = sample.displayMaximumTemperatureCelsius else { continue }
            if celsius > facts.peak?.celsius ?? -.infinity { facts.peak = Peak(at: sample.timestamp, celsius: celsius) }
        }
        facts.recordedSeconds = InsightsEngine.recordedSeconds(history: inside, now: end)
        guard facts.recordedSeconds >= enough else { return facts }
        facts.average = InsightsEngine.averageTemperature(history: inside)
        facts.coolShare = InsightsEngine.coolShare(history: inside)
        facts.warmSeconds = InsightsEngine.secondsAbove(warm, history: inside, now: end)
        facts.advice = InsightsEngine.recapAdvice(history: inside, hardwareMaximumRPM: hardwareMaximumRPM, now: end)
        return facts
    }

    /// The stretches where a sample answers the question, without crossing a hole.
    static func spans(of samples: [TelemetrySample], longestGap: TimeInterval, where holds: (TelemetrySample) -> Bool) -> [ClosedRange<Date>] {
        var spans: [ClosedRange<Date>] = []
        var open: (start: Date, last: Date)?
        for sample in samples {
            if let current = open, !holds(sample) || sample.timestamp.timeIntervalSince(current.last) > longestGap {
                spans.append(current.start...current.last)
                open = nil
            }
            guard holds(sample) else { continue }
            open = (open?.start ?? sample.timestamp, max(open?.last ?? sample.timestamp, sample.timestamp))
        }
        if let open { spans.append(open.start...open.last) }
        return spans
    }
}

/// Round moments along a stretch of time, for the axis under a picture.
enum TimeTicks {
    /// Steps of the clock on the wall: a day of 23 hours keeps its midnight.
    static func make(from start: Date, to end: Date, limit: Int = 7, calendar: Calendar = .current) -> [Date] {
        let span = end.timeIntervalSince(start)
        guard span > 0, limit > 0 else { return [] }
        let minutes = [5, 10, 15, 30, 60, 120, 180, 240, 360, 720, 1_440, 2_880, 7_200, 10_080]
        let step = minutes.first { span / Double($0 * 60) <= Double(limit) } ?? 10_080
        var ticks: [Date] = [], day = calendar.startOfDay(for: start)
        while day <= end {
            if step >= 1_440 {
                if day >= start { ticks.append(day) }
                guard let next = calendar.date(byAdding: .day, value: day < start ? 1 : step / 1_440, to: day) else { break }
                day = next
            } else {
                for minute in stride(from: 0, to: 1_440, by: step) {
                    guard let tick = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day), tick >= start, tick <= end else { continue }
                    ticks.append(tick)
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return ticks
    }
}
