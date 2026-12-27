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

    func temperatureColumns(_ count: Int) -> [Double?] {
        var columns = TrailColumns.make(temperaturePoints, count: count, from: trailStart, to: trailEnd)
        if let measuredCPUCelsius, !columns.isEmpty { columns[columns.count - 1] = measuredCPUCelsius }
        return columns
    }

    /// Fan speed over the same time, as a share of the maximum.
    func fanColumns(_ count: Int) -> [Double?] {
        guard let maximum = snapshot.fans.map(\.maximumRPM).max(), maximum > 0 else { return [] }
        let points = thermalTrail.compactMap { sample in
            sample.averageActualRPM.map { TrailColumns.Point(at: sample.timestamp, value: $0 / maximum) }
        }
        return TrailColumns.make(points, count: count, from: trailStart, to: trailEnd)
    }

    func date(ofColumn column: Int, in count: Int) -> Date {
        let end = trailEnd
        return end.addingTimeInterval((Double(column + 1) / Double(max(1, count)) - 1) * end.timeIntervalSince(trailStart))
    }

    /// How fast the fans turn, from 0 when they stand still to 1.
    var fanShare: Double {
        let fans = snapshot.fans.filter { $0.maximumRPM > 0 }
        guard !fans.isEmpty else { return 0 }
        return min(1, max(0, fans.map { $0.actualRPM / $0.maximumRPM }.reduce(0, +) / Double(fans.count)))
    }

    func trend(since reference: Date, now: Date = .now) -> TemperatureTrend? {
        TemperatureTrend(current: measuredCPUCelsius, trail: temperaturePoints, since: reference, now: now)
    }
}

/// "+4° in 10 min", or what a Cool Burst has achieved so far.
struct TrendCopy: Equatable {
    /// Nil when the temperature is steady or the trail is too short.
    let change: String?
    let remark: String
    let isRelief: Bool

    @MainActor
    init(thermal: ThermalLiveState, control: ControlLiveState, unit: TemperatureUnit) {
        let began = control.coolBurstSince
        guard let trend = thermal.trend(since: began ?? .now.addingTimeInterval(-10 * 60)) else {
            (change, remark, isRelief) = (nil, thermal.mood == .silent ? "" : LocalizedCopy.text("Collecting trend"), false)
            return
        }
        guard !trend.isSteady else {
            (change, remark, isRelief) = (nil, LocalizedCopy.format("Steady · %d min", trend.minutes), false)
            return
        }
        let degrees = Int(abs(unit.convertDelta(trend.delta)).rounded())
        change = "\(trend.delta > 0 ? "+" : "−")\(degrees)°"
        remark = began == nil ? LocalizedCopy.format("in %d min", trend.minutes) : LocalizedCopy.text("since the click")
        isRelief = trend.delta < 0 && began != nil
    }

    var text: String { [change, remark].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ") }
}

/// The time and the value under the pointer, on any chart of the trail.
private struct TrailInspector: ViewModifier {
    let columns: [Double?]
    let date: (Int) -> Date
    let unit: TemperatureUnit
    @Environment(\.pixelTheme) private var theme
    @State private var width: CGFloat = 0
    @State private var column: Int?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    let next = width > 0 ? Int(point.x / width * CGFloat(columns.count)) : nil
                    column = next.flatMap { columns.indices.contains($0) && columns[$0] != nil ? $0 : nil }
                case .ended:
                    column = nil
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let column, columns.indices.contains(column), let value = columns[column] {
                    let x = (CGFloat(column) + 0.5) / CGFloat(columns.count) * width
                    theme.ink.frame(width: 2).frame(maxHeight: .infinity).offset(x: x - 1).opacity(0.5).allowsHitTesting(false)
                    Text(verbatim: "\(Readout.time(date(column))) · \(unit.degreesWithUnit(value))")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.ground)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(width: 104, height: 22)
                        .background(theme.ink, in: PixelRect(4))
                        .offset(x: min(max(4, x - 52), max(4, width - 108)), y: -6)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// Reads the trail under the pointer: when it was, and how hot.
    func inspectsTrail(_ columns: [Double?], date: @escaping (Int) -> Date, unit: TemperatureUnit) -> some View {
        modifier(TrailInspector(columns: columns, date: date, unit: unit))
    }
}
