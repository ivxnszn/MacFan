import Foundation

/// Thirty days on one sheet: a row for each day, a column for every five
/// minutes. Minutes nobody recorded stay empty.
struct HeatMap: Equatable, Sendable {
    static let columns = 288
    static let step: TimeInterval = 300

    struct Day: Equatable, Sendable, Identifiable {
        /// Midnight, by the clock of this Mac.
        let start: Date
        /// The highest temperature of each column.
        fileprivate(set) var celsius: [Double?]

        var id: Date { start }
        var peak: Double? { celsius.compactMap(\.self).max() }
        var isEmpty: Bool { !celsius.contains { $0 != nil } }
    }

    /// From the oldest day to today.
    private(set) var days: [Day] = []

    static let empty = HeatMap()

    private init() {}

    init(readings: [TrailColumns.Point], days count: Int = 30, now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        days = (0..<max(1, count)).reversed().compactMap { ago in
            calendar.date(byAdding: .day, value: -ago, to: today).map { Day(start: $0, celsius: [Double?](repeating: nil, count: Self.columns)) }
        }
        let rows = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1.start, $0) })
        for reading in readings where reading.value.isFinite {
            guard let row = rows[calendar.startOfDay(for: reading.at)] else { continue }
            let column = Self.column(of: reading.at, calendar: calendar)
            days[row].celsius[column] = max(days[row].celsius[column] ?? -.infinity, reading.value)
        }
    }

    /// By the hour the clock shows, so a day of 23 or 25 hours keeps its columns.
    static func column(of date: Date, calendar: Calendar = .current) -> Int {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return min(columns - 1, ((time.hour ?? 0) * 60 + (time.minute ?? 0)) / 5)
    }

    func date(row: Int, column: Int, calendar: Calendar = .current) -> Date? {
        guard days.indices.contains(row), (0..<Self.columns).contains(column) else { return nil }
        return calendar.date(bySettingHour: column / 12, minute: column % 12 * 5, second: 0, of: days[row].start)
    }

    var isEmpty: Bool { days.allSatisfy(\.isEmpty) }
    /// Days with at least one reading.
    var recordedDays: Int { days.count { !$0.isEmpty } }
}

/// The colour of a temperature that is not the current one. The steps differ in
/// brightness as well as in hue.
struct HeatInk: Equatable, Sendable {
    let cool: UInt32
    let working: UInt32
    let hot: UInt32
    let critical: UInt32
    let empty: UInt32

    static func of(_ style: AppStyle, mood: PixelMood) -> HeatInk {
        let palette = style.palette(mood)
        func shade(_ share: Double) -> UInt32 { StylePalette.mix(palette.ink, into: palette.ground, share) }
        return switch style {
        case .horizon: HeatInk(cool: shade(0.26), working: 0xa06c96, hot: 0xff8558, critical: 0xffe08a, empty: shade(0.08))
        case .paper: HeatInk(cool: shade(0.18), working: shade(0.36), hot: 0xf04a10, critical: 0x9c002c, empty: shade(0.05))
        case .pocket: HeatInk(cool: shade(0.28), working: shade(0.5), hot: shade(0.76), critical: palette.ink, empty: shade(0.08))
        case .lines: HeatInk(cool: 0x3d5f6b, working: 0xa38d3a, hot: 0xff9466, critical: 0xffd3df, empty: shade(0.07))
        }
    }

    func color(_ celsius: Double?) -> UInt32 {
        switch PixelMood.current(cpuCelsius: celsius, thermalPressure: false) {
        case .silent: empty
        case .cool: cool
        case .working: working
        case .hot: hot
        case .critical: critical
        }
    }
}
