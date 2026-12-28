import SwiftUI

/// The clock under the picture, column for column.
struct TimeAxis: View {
    @Environment(\.pixelTheme) private var theme
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    static let height: CGFloat = 22

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, span = trail.end.timeIntervalSince(trail.start)
            let ticks = TimeTicks.make(from: trail.start, to: trail.end, limit: width < 1_000 ? 6 : 8)
            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.self) { tick in
                    let x = layout.x(of: trail.columnLength > 0 ? tick.timeIntervalSince(trail.start) / trail.columnLength : 0, count: trail.count, width: width)
                    // The last label stays clear of "now", the first one of the edge.
                    if x > layout.leading + 26, x < width - 126 {
                        theme.label.frame(width: 2, height: 5).offset(x: (x / 2).rounded() * 2)
                        label(name(tick, span: span)).frame(width: 80).offset(x: x - 39, y: 7)
                    }
                }
                label(trail.isLive ? LocalizedCopy.text("Now") : Readout.time(trail.end))
                    .frame(width: width - PanoramaLayout.margin, alignment: .trailing)
                    .offset(y: 7)
            }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).monospacedDigit().foregroundStyle(theme.label).lineLimit(1).fixedSize()
    }

    private func name(_ date: Date, span: TimeInterval) -> String {
        if span <= 2 * 86_400 { return Readout.time(date) }
        return span <= 8 * 86_400
            ? date.formatted(.dateTime.weekday(.abbreviated).day().locale(LocalizedCopy.locale))
            : date.formatted(.dateTime.day().month(.abbreviated).locale(LocalizedCopy.locale))
    }
}

/// What happened under the picture, on the same clock: builds, slowdowns, and
/// the time MacFan decided the fans.
struct EventLanes: View {
    @Environment(\.pixelTheme) private var theme
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    let facts: HistoryFacts

    private struct Lane: Identifiable {
        let id: String
        let name: String
        let spans: [ClosedRange<Date>]
        let isHeat: Bool
    }

    private var lanes: [Lane] {
        let builds = facts.events.filter { if case .build = $0.kind { true } else { false } }.map { $0.start...max($0.start, $0.end) }
        let slowed = facts.events.filter { $0.kind == .slowdown }.map { $0.start...max($0.start, $0.end) }
        // An empty lane says nothing, so it is not drawn.
        return [
            Lane(id: "builds", name: LocalizedCopy.text("Builds"), spans: builds, isHeat: false),
            Lane(id: "slowed", name: LocalizedCopy.text("Slowed by macOS"), spans: slowed, isHeat: true),
            Lane(id: "control", name: LocalizedCopy.text("Fans set by MacFan"), spans: facts.controlled, isHeat: false)
        ].filter { !$0.spans.isEmpty }
    }

    var body: some View {
        let trail = trail, layout = layout, theme = theme
        VStack(spacing: 4) {
            ForEach(lanes) { lane in
                let spans = lane.spans, ink = lane.isHeat ? theme.accent : theme.ink
                ZStack(alignment: .leading) {
                    PixelDrawing { context, size in
                        context.fill(Path(CGRect(x: layout.leading, y: 5, width: size.width - layout.leading, height: 2)), color: theme.track)
                        var marks = Path()
                        for span in spans where trail.columnLength > 0 {
                            func x(_ date: Date) -> CGFloat {
                                let column = min(Double(trail.count), max(0, date.timeIntervalSince(trail.start) / trail.columnLength))
                                return (layout.x(of: column, count: trail.count, width: size.width) / 2).rounded() * 2
                            }
                            let left = x(span.lowerBound)
                            marks.addRect(CGRect(x: left, y: 1, width: max(4, x(span.upperBound) - left), height: 10))
                        }
                        context.fill(marks, color: ink)
                    }
                    .frame(height: 12)
                    Text(lane.name)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.label)
                        .lineLimit(1)
                        .frame(width: max(0, layout.leading - PanoramaLayout.margin - 12), alignment: .leading)
                        .padding(.leading, PanoramaLayout.margin)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(lane.name)
                .accessibilityValue(Readout.duration(spans.reduce(0) { $0 + $1.upperBound.timeIntervalSince($1.lowerBound) }, showsSeconds: true))
            }
        }
    }
}
