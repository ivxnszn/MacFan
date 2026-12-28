import Foundation

/// Turns compiler activity into one entry per build. A build pauses between
/// phases (linking, tests, the next target), so it ends only after a quiet
/// spell, and it ends at the last activity rather than at the end of the wait.
struct BuildReplayRules: Sendable {
    static let quietSpell: TimeInterval = 25
    static let shortestBuild: TimeInterval = 10
    static let limit = 40

    private(set) var builds: [BuildReplay] = []
    private var open: BuildReplay?
    private var lastActivity = Date.distantPast
    private var slowedAtStart: TimeInterval = 0

    /// Builds kept from an earlier session, oldest first.
    mutating func restore(_ kept: [BuildReplay]) {
        let known = Set(builds.map(\.startedAt))
        builds = Array((kept.filter { !known.contains($0.startedAt) } + builds).sorted { $0.startedAt < $1.startedAt }.suffix(Self.limit))
    }

    mutating func clear() { builds = [] }

    var visibleBuilds: [BuildReplay] {
        guard let open, lastActivity.timeIntervalSince(open.startedAt) >= Self.shortestBuild else { return builds }
        return builds + [open]
    }

    mutating func observe(samples: [ProcessEnergySample], cpuCelsius: Double?, slowedSeconds: TimeInterval, at date: Date) {
        let builders = samples.filter { CoderDiagnostics.isBuildProcess($0.name) && ($0.energyNanojoules ?? 0) > 0 }
        guard !builders.isEmpty else {
            if date.timeIntervalSince(lastActivity) >= Self.quietSpell { finish() }
            return
        }
        // Waking from sleep can hide the quiet spell between two samples.
        if open != nil, date.timeIntervalSince(lastActivity) >= Self.quietSpell { finish() }

        if open == nil { slowedAtStart = slowedSeconds }
        var build = open ?? BuildReplay(startedAt: date, endedAt: nil, processNames: [], peakCelsius: nil, energyNanojoules: 0, slowedSeconds: 0)
        build.processNames = Array(Set(build.processNames + builders.map(\.name))).sorted()
        if let cpuCelsius { build.peakCelsius = max(build.peakCelsius ?? cpuCelsius, cpuCelsius) }
        build.energyNanojoules = (build.energyNanojoules ?? 0) + builders.compactMap(\.energyNanojoules).reduce(0, +)
        build.slowedSeconds = max(0, slowedSeconds - slowedAtStart)
        // A compiler that belongs to nothing says no more than its own name.
        let owned = builders.filter { $0.projectRoot != nil || $0.appName != nil }
        if let main = owned.max(by: { ($0.energyNanojoules ?? 0) < ($1.energyNanojoules ?? 0) }) { build.project = main.owner }
        open = build
        lastActivity = date
    }

    private mutating func finish() {
        guard var build = open else { return }
        open = nil
        guard lastActivity.timeIntervalSince(build.startedAt) >= Self.shortestBuild else { return }
        build.endedAt = lastActivity
        builds.append(build)
        if builds.count > Self.limit { builds.removeFirst(builds.count - Self.limit) }
    }
}
