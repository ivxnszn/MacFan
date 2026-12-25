import SwiftUI

/// What the live session chart can draw.
enum SystemChartMetric: String {
    case cpu = "CPU"
    case memory = "Memory"
    case gpu = "GPU"
    case network = "Network"

    var title: String { LocalizedCopy.text(rawValue) }

    var color: Color {
        switch self {
        case .cpu: .macFanBlue
        case .memory: .macFanCyan
        case .gpu: .macFanVioletLight
        case .network: .macFanSky
        }
    }

    func value(of point: SystemUsagePoint) -> Double? {
        switch self {
        case .cpu: point.cpu
        case .memory: point.memory
        case .gpu: point.gpu
        case .network: point.network
        }
    }

    func text(_ value: Double) -> String {
        self == .network ? Readout.rate(kilobytesPerSecond: value).text : "\(Int(value.rounded()))%"
    }

    func ceiling(for values: [Double]) -> Double {
        self == .network ? ChartScale.rateCeiling(peakKilobytesPerSecond: values.max() ?? 0) : 100
    }

    /// The drawing area. A rate needs more room for its axis than a percentage.
    func plot(in size: CGSize) -> CGRect {
        let leading: CGFloat = self == .network ? 64 : 34
        return CGRect(x: leading, y: 8, width: max(size.width - leading - 10, 1), height: max(size.height - 28, 1))
    }
}

private struct SystemChartDatum: Equatable {
    let timestamp: Date
    let value: Double
}

private struct SystemChartPresentation: Equatable {
    let values: [SystemChartDatum]
    let start: Date
    let end: Date
    /// The value at the top of the axis: 100 for a percentage, a round rate
    /// above the peak for the network.
    let ceiling: Double
    let gapThreshold: TimeInterval
    let hoverTolerance: TimeInterval

    static func make(points: [SystemUsagePoint], metric: SystemChartMetric) -> Self? {
        let values = points.compactMap { point in
            metric.value(of: point).map { SystemChartDatum(timestamp: point.timestamp, value: $0) }
        }
        guard let first = values.first?.timestamp, let last = values.last?.timestamp else { return nil }
        return Self(
            values: values,
            start: first,
            end: max(last, first.addingTimeInterval(1)),
            ceiling: metric.ceiling(for: values.map(\.value)),
            gapThreshold: 10,
            hoverTolerance: 4.5
        )
    }
}

struct SystemSessionChart: View {
    let points: [SystemUsagePoint]
    let metric: SystemChartMetric
    private let data: SystemChartPresentation?
    @State private var inspectedDate: Date?

    init(points: [SystemUsagePoint], metric: SystemChartMetric) {
        self.points = points
        self.metric = metric
        data = .make(points: points, metric: metric)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            SystemSessionLines(data: data, metric: metric)
                .equatable()
            if let data {
                SystemSessionCrosshair(data: data, metric: metric, date: inspectedDate)
                GeometryReader { proxy in
                    Color.clear
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .ended:
                                inspectedDate = nil
                            case .active(let point):
                                updateInspection(x: point.x, width: proxy.size.width, data: data)
                            }
                        }
                }
                if let inspectedDate,
                   let value = nearestSystemPoint(to: inspectedDate, in: data.values, tolerance: data.hoverTolerance) {
                    Text("\(value.timestamp.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(LocalizedCopy.locale))) · \(metric.text(value.value))")
                        .macFanInspectionPill()
                        .foregroundStyle(Color.macFanPrimary)
                        .padding(7)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .background(Color.black.opacity(0.07), in: PixelRect(10))
        .clipShape(PixelRect(10))
        .animation(MacFanMetrics.springFast, value: inspectedDate != nil)
        .focusable()
        .focusEffectDisabled()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LocalizedCopy.format("%@ session chart", metric.title))
        .accessibilityValue(data?.values.last.map { metric.text($0.value) } ?? LocalizedCopy.text("Collecting"))
        .accessibilityAdjustableAction { direction in stepInspection(direction, data: data) }
        .onChange(of: metric) { _, _ in inspectedDate = nil }
    }

    private func updateInspection(x: CGFloat, width: CGFloat, data: SystemChartPresentation) {
        let plot = metric.plot(in: CGSize(width: width, height: 0))
        let fraction = min(max((x - plot.minX) / plot.width, 0), 1)
        let proposed = data.start.addingTimeInterval(data.end.timeIntervalSince(data.start) * Double(fraction))
        let next = nearestSystemPoint(to: proposed, in: data.values, tolerance: data.hoverTolerance)?.timestamp
        if next != inspectedDate { inspectedDate = next }
    }

    private func stepInspection(_ direction: AccessibilityAdjustmentDirection, data: SystemChartPresentation?) {
        guard let data, !data.values.isEmpty else { return }
        let current = inspectedDate.flatMap { date in
            data.values.indices.min {
                abs(data.values[$0].timestamp.timeIntervalSince(date)) < abs(data.values[$1].timestamp.timeIntervalSince(date))
            }
        } ?? (direction == .increment ? -1 : data.values.count)
        let offset = direction == .increment ? 1 : -1
        inspectedDate = data.values[min(max(current + offset, 0), data.values.count - 1)].timestamp
    }
}

private struct SystemSessionLines: View, Equatable {
    let data: SystemChartPresentation?
    let metric: SystemChartMetric

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let plot = metric.plot(in: size)
            let ceiling = data?.ceiling ?? 100
            for quarter in 0...4 {
                let y = plot.maxY - CGFloat(quarter) / 4 * plot.height
                var grid = Path()
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
                context.stroke(grid, with: .color(Color.white.opacity(quarter == 0 ? 0.085 : 0.04)), lineWidth: 0.5)
                if data != nil, quarter.isMultiple(of: 2) {
                    context.draw(Text(metric.text(ceiling * Double(quarter) / 4)).font(.macFanChartTick).foregroundStyle(Color.macFanMuted), at: CGPoint(x: plot.minX - 6, y: y), anchor: .trailing)
                }
            }
            guard let data, data.values.count > 1 else {
                context.draw(Text(LocalizedCopy.text("Collecting session activity…")).font(.macFanChartTick).foregroundStyle(Color.macFanMuted), at: CGPoint(x: plot.midX, y: plot.midY))
                return
            }

            let positions = ChartTimebase.xPositions(
                timestamps: data.values.map(\.timestamp),
                plotMinX: Double(plot.minX),
                plotWidth: Double(plot.width)
            )
            var segments: [[CGPoint]] = []
            var current: [CGPoint] = []
            var previousTimestamp: Date?
            for (datum, x) in zip(data.values, positions) {
                if let previousTimestamp, datum.timestamp.timeIntervalSince(previousTimestamp) > data.gapThreshold {
                    if !current.isEmpty { segments.append(current) }
                    current = []
                }
                current.append(CGPoint(x: CGFloat(x), y: plot.maxY - CGFloat(min(max(datum.value / data.ceiling, 0), 1)) * plot.height))
                previousTimestamp = datum.timestamp
            }
            if !current.isEmpty { segments.append(current) }

            for segment in segments {
                context.fill(.pixelArea(segment, to: plot.maxY), with: .color(metric.color.opacity(0.1)))
                context.fill(.pixelLine(segment), with: .color(metric.color))
            }

            context.draw(Text(data.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(LocalizedCopy.locale))).font(.macFanChartTick).foregroundStyle(Color.macFanMuted), at: CGPoint(x: plot.minX, y: plot.maxY + 16), anchor: .leading)
            context.draw(Text(LocalizedCopy.text("Now")).font(.macFanChartTick).foregroundStyle(Color.macFanMuted), at: CGPoint(x: plot.maxX, y: plot.maxY + 16), anchor: .trailing)
        }
    }
}

private struct SystemSessionCrosshair: View {
    let data: SystemChartPresentation
    let metric: SystemChartMetric
    let date: Date?

    var body: some View {
        Canvas { context, size in
            guard let date,
                  let datum = nearestSystemPoint(to: date, in: data.values, tolerance: data.hoverTolerance) else { return }
            let plot = metric.plot(in: size)
            let span = max(data.end.timeIntervalSince(data.start), 1)
            let x = plot.minX + CGFloat(datum.timestamp.timeIntervalSince(data.start) / span) * plot.width
            let y = plot.maxY - CGFloat(min(max(datum.value / data.ceiling, 0), 1)) * plot.height
            var rule = Path()
            rule.move(to: CGPoint(x: x, y: plot.minY))
            rule.addLine(to: CGPoint(x: x, y: plot.maxY))
            context.stroke(rule, with: .color(Color.macFanPrimary.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            context.fill(.pixelDot(at: CGPoint(x: x, y: y), size: 8), with: .color(metric.color))
        }
        .allowsHitTesting(false)
    }
}

private func nearestSystemPoint(
    to date: Date,
    in points: [SystemChartDatum],
    tolerance: TimeInterval
) -> SystemChartDatum? {
    guard !points.isEmpty else { return nil }
    var lower = 0
    var upper = points.count
    while lower < upper {
        let middle = (lower + upper) / 2
        if points[middle].timestamp < date { lower = middle + 1 } else { upper = middle }
    }
    let nearest = [lower - 1, lower]
        .filter { points.indices.contains($0) }
        .min { abs(points[$0].timestamp.timeIntervalSince(date)) < abs(points[$1].timestamp.timeIntervalSince(date)) }
        .map { points[$0] }
    return nearest.flatMap { abs($0.timestamp.timeIntervalSince(date)) <= tolerance ? $0 : nil }
}
