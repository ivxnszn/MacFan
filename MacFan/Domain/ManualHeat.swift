import Foundation

/// The temperature a Manual curve follows.
///
/// The hottest sensor of the processor jumps by twenty degrees when one core
/// wakes up, and is back three seconds later. Fans that answer every jump can
/// be heard hunting and cool nothing. So a rise counts once it lasts, a fall
/// counts later still, and real heat counts at once.
struct CurveTemperature: Sendable {
    /// Seconds for about two thirds of the way.
    static let rise = 15.0, fall = 30.0
    /// From here on the reading itself is followed, without any delay.
    static let hot = ThermalEvents.hot
    /// A smaller change of speed is not worth an order below `hot`.
    static let smallestStep = 150.0
    /// After a longer silence, such as sleep, the past says nothing.
    static let longestGap = 60.0

    private(set) var celsius: Double?
    private var readAt: Date?

    mutating func read(_ reading: Double?, at date: Date) {
        guard let reading, reading.isFinite else {
            celsius = nil
            readAt = nil
            return
        }
        let elapsed = readAt.map { max(0, date.timeIntervalSince($0)) } ?? .infinity
        readAt = date
        guard let before = celsius, reading < Self.hot, elapsed < Self.longestGap else {
            celsius = reading
            return
        }
        celsius = before + (reading - before) * (1 - exp(-elapsed / (reading > before ? Self.rise : Self.fall)))
    }
}

/// Whether Manual is raised to full speed because the Mac is too hot for it.
///
/// Giving the fans back to macOS instead would stop them first, at the worst
/// moment. The owner's speed returns once the Mac has been cooler for a while.
struct ManualHeatGuard: Sendable {
    /// Two degrees before the helper raises the fans by itself.
    static let limit = CriticalHeat.celsius - 2
    static let cooled = 80.0
    static let hold: TimeInterval = 15

    private(set) var isRaised = false
    private var cooledAt: Date?

    mutating func read(_ hottest: Double?, at date: Date) {
        guard let hottest, hottest.isFinite else { return }
        if hottest >= Self.limit { return raise() }
        guard isRaised else { return }
        guard hottest < Self.cooled else {
            cooledAt = nil
            return
        }
        let start = cooledAt ?? date
        cooledAt = start
        if date.timeIntervalSince(start) >= Self.hold {
            isRaised = false
            cooledAt = nil
        }
    }

    /// Also when the helper did it first: it has sensors of its own.
    mutating func raise() {
        isRaised = true
        cooledAt = nil
    }
}
