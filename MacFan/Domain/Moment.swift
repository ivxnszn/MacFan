import Foundation

/// One recorded minute: how hot it was, how hard the Mac worked, and who asked
/// for it. This is what answers "why was it hot at 15:10?". A value that was not
/// measured stays nil.
struct Moment: Equatable, Sendable, Identifiable {
    struct Share: Equatable, Sendable, Codable {
        var name: String
        var process: String
        var watts: Double
    }

    /// The beginning of the minute.
    var at: Date
    /// The highest temperature of the minute.
    var celsius: Double?
    var fanRPM: Double?
    var cpuPercent: Double?
    var gpuPercent: Double?
    var memoryPercent: Double?
    var watts: Double?
    /// The projects that drew the most, first one first.
    var projects: [Share] = []

    var id: Date { at }
}

/// Turns the readings of a minute into one `Moment`. Load and power are
/// averages; the temperature is the peak, like in every chart.
struct MomentRecorder: Sendable {
    static let length: TimeInterval = 60
    static let projectLimit = 3

    private struct Mean: Sendable {
        private var total = 0.0
        private var count = 0.0

        mutating func add(_ value: Double?) {
            guard let value, value.isFinite else { return }
            total += value
            count += 1
        }

        var value: Double? { count > 0 ? total / count : nil }
    }

    private var minute: TimeInterval?
    private var peak: Double?
    private var fan = Mean(), cpu = Mean(), gpu = Mean(), memory = Mean(), watts = Mean()
    private var projects: [String: (process: String, watts: Double)] = [:]
    private var readings = 0.0

    /// Returns the minute that has just ended, once.
    mutating func observe(
        celsius: Double?, fanRPM: Double?, vitals: VitalsTrail.Vitals?, projects groups: [ProjectEnergyGroup], at date: Date
    ) -> Moment? {
        let now = (date.timeIntervalSince1970 / Self.length).rounded(.down) * Self.length
        let finished = minute == now ? nil : finish()
        if finished != nil || minute != now { self = MomentRecorder() }
        minute = now
        if let celsius, celsius.isFinite { peak = max(peak ?? celsius, celsius) }
        fan.add(fanRPM)
        cpu.add(vitals?.cpu)
        gpu.add(vitals?.gpu)
        memory.add(vitals?.memory)
        watts.add(vitals?.watts)
        readings += 1
        for group in groups {
            guard let drawn = group.watts, drawn >= ProjectEnergyGrouping.visibleWatts else { continue }
            projects[group.project] = (group.topProcess, (projects[group.project]?.watts ?? 0) + drawn)
        }
        return finished
    }

    /// The minute that is not over yet, with what it has seen until now.
    var current: Moment? { finish() }

    private func finish() -> Moment? {
        guard let minute, readings > 0 else { return nil }
        var shares: [Moment.Share] = []
        for (name, project) in projects {
            let mean = project.watts / readings
            if mean >= ProjectEnergyGrouping.visibleWatts { shares.append(.init(name: name, process: project.process, watts: mean)) }
        }
        shares.sort { $0.watts == $1.watts ? $0.name < $1.name : $0.watts > $1.watts }
        return Moment(
            at: Date(timeIntervalSince1970: minute), celsius: peak, fanRPM: fan.value, cpuPercent: cpu.value,
            gpuPercent: gpu.value, memoryPercent: memory.value, watts: watts.value,
            projects: Array(shares.prefix(Self.projectLimit))
        )
    }
}
