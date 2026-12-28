import SwiftUI

/// The last hour, day, week or month. The picture above is its chart; this page
/// says what stood out, and which day to look at next.
struct HistoryPage: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    @State private var facts = HistoryFacts.empty
    @State private var peakMoment: Moment?
    @State private var map = HeatMap.empty
    @State private var clears = false

    /// What the facts below were read from.
    private struct Source: Equatable {
        let range: HistoryRange
        let day: Date?
        let generation: UInt
        let revision: UInt
    }

    var body: some View {
        let panorama = router.panorama
        VStack(alignment: .leading, spacing: 28) {
            VStack(spacing: 6) {
                TimeAxis(trail: trail, layout: layout)
                    .overlay(alignment: .topLeading) { FigureTime(panorama: panorama).padding(.leading, layout.inset).padding(.top, 7) }
                EventLanes(trail: trail, layout: layout, facts: facts)
            }
            VerdictRow(router: router, idle: idle) {
                RangeChoice(day: panorama.day) { range in
                    panorama.closeDay()
                    thermal.selectedRange = range
                }
            }
            .padding(.horizontal, PanoramaLayout.margin)
            FactRow(facts: facts).padding(.horizontal, PanoramaLayout.margin)
            HStack(alignment: .top, spacing: 40) {
                MonthMap(map: map, openDay: panorama.day) { day in open(day) }
                EventList(events: facts.events, panorama: panorama, trail: trail).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, PanoramaLayout.margin)
            footer.padding(.horizontal, PanoramaLayout.margin)
        }
        .padding(.top, 2)
        .task(id: source) { await read() }
        .task(id: thermal.historyGeneration) {
            while !Task.isCancelled {
                map = await model.heatMap()
                try? await Task.sleep(for: .seconds(HeatMap.step))
            }
        }
        .confirmationDialog(LocalizedCopy.text("Clear all local history?"), isPresented: $clears, titleVisibility: .visible) {
            Button(LocalizedCopy.text("Clear history"), role: .destructive) {
                panorama.closeDay()
                model.clearHistory()
            }
            Button(LocalizedCopy.text("Keep history"), role: .cancel) {}
        } message: {
            Text(LocalizedCopy.text("This permanently removes the temperatures, builds, slowdowns and project names kept on this Mac."))
        }
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Remark(LocalizedCopy.text("Everything stays on this Mac: every reading for a day, one a minute for a week, one every five minutes for a month."))
            SmallButton(LocalizedCopy.text("Clear local history")) { clears = true }.accessibilityIdentifier("history-clear")
        }
    }

    private var source: Source {
        Source(
            range: thermal.selectedRange, day: router.panorama.day, generation: thermal.historyGeneration,
            revision: router.panorama.day == nil ? thermal.historyRevision : 0
        )
    }

    private func read() async {
        let from = trail.start, to = trail.end, day = router.panorama.day
        let samples = day == nil ? thermal.history : await model.samples(from: from, to: to, bucket: 300)
        let gap = day == nil ? thermal.selectedRange.gapThreshold : 900
        let builds = await model.builds(from: from, to: to)
        let next = HistoryFacts.make(
            samples: samples, builds: builds, slowdowns: model.throttleJournal.episodes(from: from, to: to),
            from: from, to: to, longestGap: gap, hardwareMaximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max()
        )
        let moment = if let peak = next.peak { await model.hottestMoment(from: peak.at.addingTimeInterval(-60), to: peak.at.addingTimeInterval(gap / 3)) } else { Moment?.none }
        guard !Task.isCancelled else { return }
        facts = next
        peakMoment = moment
    }

    private var idle: MachineVerdict {
        guard let peak = facts.peak else {
            return MachineVerdict(title: LocalizedCopy.text("Nothing recorded yet."), reason: LocalizedCopy.text("MacFan writes one line a minute while it runs."))
        }
        let build = facts.events.lazy.compactMap { event in if case .build(let build) = event.kind { build } else { nil } }
            .first { ($0.peakCelsius ?? 0) >= peak.celsius - 1 }
        let who = if let build { " " + build.title + "." } else {
            peakMoment?.projects.first.map { " " + LocalizedCopy.format("%@ was using %@.", $0.name, Readout.watts($0.watts, digits: 0)) } ?? ""
        }
        return MachineVerdict(title: LocalizedCopy.format("Peak at %@.", settings.temperatureUnit.degrees(peak.celsius)), reason: Readout.moment(peak.at) + "." + who)
    }

    private func open(_ day: HeatMap.Day) {
        guard !day.isEmpty else { return }
        Task {
            let end = min(Calendar.current.date(byAdding: .day, value: 1, to: day.start) ?? day.start.addingTimeInterval(86_400), .now)
            let samples = await model.samples(from: day.start, to: end, bucket: 300)
            let trail = PanoramaTrail(
                samples: samples, from: day.start, to: end, count: max(1, Int(end.timeIntervalSince(day.start) / 300)),
                maximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max(), longestGap: 900, bucket: 300, live: nil
            )
            router.panorama.open(day.start, trail: trail)
            MacFanHaptics.success()
        }
    }
}

/// Under the large figure, the moment it speaks of. The page is about the past,
/// and the figure is not until the pointer says so.
private struct FigureTime: View {
    @Environment(\.pixelTheme) private var theme
    let panorama: PanoramaModel

    var body: some View {
        Text(panorama.cursor.map { Readout.moment($0.date) } ?? LocalizedCopy.text(panorama.day == nil ? "Now" : "Peak"))
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(theme.ink)
            .lineLimit(1)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// One hour to thirty days, or the day that is open.
private struct RangeChoice: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let day: Date?
    let choose: (HistoryRange) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let day {
                Text(Readout.moment(day, showsTime: false)).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).fixedSize().padding(.trailing, 12)
            }
            ForEach(HistoryRange.allCases) { range in
                UnderlinedChoice(title: range.shortTitle, isSelected: day == nil && thermal.selectedRange == range) { choose(range) }
                    .accessibilityLabel(range.title)
                    .accessibilityIdentifier("history-range-\(range.rawValue)")
            }
        }
        .padding(.trailing, -10)
    }
}

private extension HistoryRange {
    var shortTitle: String {
        switch self {
        case .hour: "1 h"
        case .sixHours: "6 h"
        case .day: "24 h"
        case .week: LocalizedCopy.text("7 d")
        case .month: LocalizedCopy.text("30 d")
        }
    }
}

/// Four numbers, and one sentence about them.
private struct FactRow: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let facts: HistoryFacts

    var body: some View {
        let unit = settings.temperatureUnit
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 24) {
                fact(
                    facts.average == nil ? LocalizedCopy.text("Average") : LocalizedCopy.format("Average of %@", Readout.duration(facts.recordedSeconds)), facts.average.map(unit.degrees)
                )
                .help(LocalizedCopy.text("Only the time MacFan recorded counts."))
                fact(LocalizedCopy.format("Under %@", unit.degrees(ThermalPalette.violetMinimum)), facts.coolShare.map { "\(Int(($0 * 100).rounded()))" }, "%")
                time(LocalizedCopy.format("Above %@", unit.degrees(HistoryFacts.warm)), facts.average == nil ? nil : facts.warmSeconds)
                time(LocalizedCopy.text("Slowed by macOS"), facts.recordedSeconds < 1 && facts.slowedSeconds < 1 ? nil : facts.slowedSeconds)
            }
            if let advice { Remark(advice) }
        }
    }

    private func fact(_ name: String, _ value: String?, _ unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Figure(value ?? "—", unit: value == nil ? "" : unit)
            Text(name).font(.system(size: 13)).foregroundStyle(theme.label).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func time(_ name: String, _ seconds: TimeInterval?) -> some View {
        fact(name, seconds.map { $0 < 1 ? "0 min" : Readout.duration($0) })
    }

    private var advice: String? {
        switch facts.advice {
        case .slowFans(let delay): LocalizedCopy.format("The fans needed %@ to follow the heat. Smart starts them earlier.", Readout.duration(delay))
        case .longHeat: LocalizedCopy.text("Long loads kept it hot. Smart starts the fans earlier.")
        case .mostlyCool: LocalizedCopy.text("Most of the time it had nothing to do.")
        case nil: facts.average == nil ? LocalizedCopy.text("An average needs ten recorded minutes.") : nil
        }
    }
}

/// A month on one sheet. The header reads the square under the pointer; a click
/// opens its day in the picture.
private struct MonthMap: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let map: HeatMap
    let openDay: Date?
    let open: (HeatMap.Day) -> Void
    @State private var cell: Cell?

    private struct Cell: Equatable { var row: Int, column: Int }
    private static let size = CGSize(width: 576, height: 180)

    var body: some View {
        let ink = HeatInk.of(settings.style, mood: thermal.mood), rows = max(1, map.days.count)
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: header) { EmptyView() }
            Sheet(map: map, ink: ink).equatable()
                .frame(width: Self.size.width, height: Self.size.height)
                .overlay(alignment: .topLeading) { marks(rows) }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    let next: Cell? = if case .active(let point) = phase { place(point, rows) } else { nil }
                    if next != cell { cell = next }
                }
                .onTapGesture(coordinateSpace: .local) { point in
                    let row = place(point, rows).row
                    if map.days.indices.contains(row) { open(map.days[row]) }
                }
                .accessibilityElement()
                .accessibilityLabel(LocalizedCopy.text("Temperature of the last 30 days, one line for each day"))
                .accessibilityValue(LocalizedCopy.format("%d days recorded", map.recordedDays))
                .accessibilityIdentifier("history-map")
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    Text(verbatim: "\(hour) h").frame(width: Self.size.width / 4, alignment: .leading)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.label)
            legend(ink)
        }
        .frame(width: Self.size.width, alignment: .leading)
    }

    private var header: String {
        let unit = settings.temperatureUnit
        guard let cell, let date = map.date(row: cell.row, column: cell.column), date <= .now else {
            guard map.recordedDays > 0, let first = map.days.first(where: { !$0.isEmpty }) else { return LocalizedCopy.text("30 days") }
            return map.recordedDays >= 29
                ? LocalizedCopy.text("30 days, one line a day. Today is the last one.")
                : LocalizedCopy.format("Recording since: %@", Readout.moment(first.start, showsTime: false))
        }
        return "\(Readout.moment(date)) · \(map.days[cell.row].celsius[cell.column].map(unit.degrees) ?? LocalizedCopy.text("nothing recorded"))"
    }

    private func place(_ point: CGPoint, _ rows: Int) -> Cell {
        Cell(
            row: min(rows - 1, max(0, Int(point.y / Self.size.height * CGFloat(rows)))),
            column: min(HeatMap.columns - 1, max(0, Int(point.x / Self.size.width * CGFloat(HeatMap.columns))))
        )
    }

    @ViewBuilder
    private func marks(_ rows: Int) -> some View {
        let line = Self.size.height / CGFloat(rows), row = cell?.row ?? map.days.firstIndex { $0.start == openDay }
        ZStack(alignment: .topLeading) {
            if let row {
                Rectangle().strokeBorder(theme.ink, lineWidth: 1).frame(width: Self.size.width + 4, height: line + 2).offset(x: -2, y: CGFloat(row) * line - 1)
            }
            if let cell { theme.ink.frame(width: 3, height: line + 6).offset(x: CGFloat(cell.column) * 2, y: CGFloat(cell.row) * line - 3) }
        }
        .allowsHitTesting(false)
    }

    private func legend(_ ink: HeatInk) -> some View {
        let unit = settings.temperatureUnit
        return HStack(spacing: 14) {
            ForEach([
                (ink.cool, LocalizedCopy.format("under %@", unit.degrees(62))), (ink.working, LocalizedCopy.format("from %@", unit.degrees(62))),
                (ink.hot, LocalizedCopy.format("from %@", unit.degrees(82))), (ink.critical, LocalizedCopy.format("from %@", unit.degrees(97)))
            ], id: \.0) { color, name in
                HStack(spacing: 6) {
                    Color(hex: color).frame(width: 10, height: 10)
                    Text(name).font(.system(size: 12)).foregroundStyle(theme.label)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Drawn once for each month and palette: 8 640 squares cost one image.
    private struct Sheet: View, Equatable {
        let map: HeatMap
        let ink: HeatInk

        var body: some View {
            PixelDrawing { context, size in
                guard let image else { return }
                context.interpolationQuality = .none
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(origin: .zero, size: size))
            }
            .background(Color(hex: ink.empty))
        }

        private var image: CGImage? {
            guard !map.days.isEmpty else { return nil }
            let width = HeatMap.columns, height = map.days.count
            var pixels = map.days.flatMap { day in day.celsius.map { 0xff00_0000 | ink.color($0) } }
            return pixels.withUnsafeMutableBytes { bytes in
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                )?.makeImage()
            }
        }
    }
}

/// What stood out, newest first. The pointer shows where; a click goes there.
private struct EventList: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let events: [ThermalEvent]
    let panorama: PanoramaModel
    let trail: PanoramaTrail
    @State private var showsAll = false
    private static let limit = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: LocalizedCopy.text("What stood out")) {
                if events.count > Self.limit {
                    SmallButton(showsAll ? LocalizedCopy.text("Show less") : LocalizedCopy.format("Show all %d", events.count)) { showsAll.toggle() }
                }
            }
            if events.isEmpty { Remark(LocalizedCopy.format("No build, no slowdown, and nothing above %@.", settings.temperatureUnit.degrees(ThermalEvents.hot))) }
            ForEach(events.prefix(showsAll ? 60 : Self.limit)) { event in
                Button { panorama.pin(event.peakAt, celsius: event.peak, in: trail) } label: { row(event) }
                    .buttonStyle(RowButtonStyle())
                    .onHover { panorama.highlight = $0 ? event.start...max(event.start, event.end) : nil }
                    .accessibilityIdentifier("history-event-\(event.id)")
            }
        }
        .onDisappear { panorama.highlight = nil }
    }

    private func row(_ event: ThermalEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title(event)).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).truncationMode(.middle)
                Text("\(Readout.moment(event.start)) · \(Readout.duration(event.duration, showsSeconds: true))").font(.system(size: 12)).monospacedDigit().foregroundStyle(theme.label).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let peak = event.peak { PastPeak(celsius: peak) }
        }
        .frame(height: 42)
        .accessibilityElement(children: .combine)
    }

    private func title(_ event: ThermalEvent) -> String {
        switch event.kind {
        case .heat: LocalizedCopy.text("Hot spell")
        case .slowdown: LocalizedCopy.text("Slowed by macOS")
        case .build(let build): build.title
        }
    }
}

extension BuildReplay {
    /// "mobile-app", or the compiler when nobody owns it.
    var title: String { LocalizedCopy.format("Build of %@", project ?? processNames.first ?? "—") }
}
