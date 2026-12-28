import Foundation
import Observation

/// Records thermal-pressure episodes from `ProcessInfo.thermalState`.
/// The journal stays in memory and in the local support folder. It never
/// notifies and never changes fan control.
@MainActor
@Observable
final class ThrottleJournal {
    private(set) var episodes: [ThrottleEpisode] = []
    private var openEpisode: ThrottleEpisode?
    @ObservationIgnored private var pausedForSleep = false
    /// Only increases. The 24-hour summary can shrink when an old episode
    /// leaves the window; a build must not lose slowdown that already happened.
    @ObservationIgnored private(set) var observedSlowdownSeconds: TimeInterval = 0
    @ObservationIgnored private var lastObservedAt: Date?
    @ObservationIgnored private var lastPressured = false
    @ObservationIgnored private let fileURL: URL?

    init(fileURL: URL? = ThrottleJournal.defaultURL) {
        self.fileURL = fileURL
        if let fileURL { episodes = Self.load(from: fileURL) }
    }

    func closeOpenEpisode(at date: Date = .now) {
        guard var open = openEpisode else { return }
        open.endedAt = date
        episodes.append(open)
        openEpisode = nil
        persist()
    }

    /// Slowdowns of a stretch of time, with the one still going on.
    func episodes(from start: Date, to end: Date) -> [ThrottleEpisode] {
        (episodes + [openEpisode].compactMap(\.self)).filter { $0.startedAt <= end && ($0.endedAt ?? end) >= start }
    }

    func isSlowed(during span: Range<Date>) -> Bool {
        !episodes(from: span.lowerBound, to: span.upperBound).isEmpty
    }

    /// The history is one thing for its owner, so clearing it clears this too.
    func clear() {
        episodes = []
        openEpisode = nil
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
    }

    func pauseForSleep(at date: Date = .now) {
        if let lastObservedAt, lastPressured {
            observedSlowdownSeconds += max(0, date.timeIntervalSince(lastObservedAt))
        }
        lastObservedAt = nil
        lastPressured = false
        closeOpenEpisode(at: date)
        pausedForSleep = true
    }

    func resumeAfterWake() {
        pausedForSleep = false
        lastObservedAt = nil
        lastPressured = false
    }

    func observe(thermalStateRaw: Int, at date: Date = .now) {
        guard !pausedForSleep else { return }
        if let lastObservedAt, lastPressured {
            observedSlowdownSeconds += max(0, date.timeIntervalSince(lastObservedAt))
        }
        lastObservedAt = date
        let pressured = thermalStateRaw >= 2
        lastPressured = pressured
        if pressured {
            if var open = openEpisode {
                open.peakStateRaw = max(open.peakStateRaw, thermalStateRaw)
                openEpisode = open
            } else {
                openEpisode = ThrottleEpisode(startedAt: date, endedAt: nil, peakStateRaw: thermalStateRaw)
            }
        } else if var open = openEpisode {
            open.endedAt = date
            episodes.append(open)
            openEpisode = nil
            persist()
        }
    }

    /// Recent slowdown only. Lifetime totals would keep saying a build was
    /// slowed long after the episode ended, and sleep must not be counted.
    func slowedSeconds(now: Date = .now, window: TimeInterval = 24 * 60 * 60) -> TimeInterval {
        let cutoff = now.addingTimeInterval(-window)
        let closed = episodes.reduce(0.0) { total, episode in
            let end = episode.endedAt ?? now
            guard end >= cutoff else { return total }
            let start = max(episode.startedAt, cutoff)
            return total + max(0, end.timeIntervalSince(start))
        }
        let open = openEpisode.map { episode -> TimeInterval in
            let start = max(episode.startedAt, cutoff)
            return max(0, now.timeIntervalSince(start))
        } ?? 0
        return closed + open
    }

    var slowedSeconds: TimeInterval { slowedSeconds() }

    private func persist() {
        let trimmed = Array(episodes.suffix(200))
        episodes = trimmed
        guard let fileURL, let data = try? JSONEncoder().encode(trimmed) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func load(from url: URL) -> [ThrottleEpisode] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ThrottleEpisode].self, from: data)) ?? []
    }

    nonisolated static var defaultURL: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return root.appendingPathComponent("MacFan/throttle-journal.json")
    }
}

/// Notices builds from compiler activity. The rules live in `BuildReplayRules`.
@MainActor
@Observable
final class BuildReplayDetector {
    /// Oldest first, with the build that is still running at the end.
    private(set) var visibleBuilds: [BuildReplay] = []
    @ObservationIgnored private var rules = BuildReplayRules()
    /// Called once for every build that has just ended.
    @ObservationIgnored var onFinish: ((BuildReplay) -> Void)?

    func restore(_ kept: [BuildReplay]) {
        rules.restore(kept)
        visibleBuilds = rules.visibleBuilds
    }

    func clear() {
        rules.clear()
        visibleBuilds = rules.visibleBuilds
    }

    func observe(samples: [ProcessEnergySample], cpuCelsius: Double?, slowedSeconds: TimeInterval, at date: Date = .now) {
        let last = rules.builds.last
        rules.observe(samples: samples, cpuCelsius: cpuCelsius, slowedSeconds: slowedSeconds, at: date)
        if let newest = rules.builds.last, newest != last { onFinish?(newest) }
        if visibleBuilds != rules.visibleBuilds { visibleBuilds = rules.visibleBuilds }
    }
}
