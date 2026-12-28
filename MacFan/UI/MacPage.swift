import AppKit
import SwiftUI

/// The machine itself: its sensors on one shared scale, and beside them its
/// cores, memory, battery, disk and network.
struct MacPage: View {
    @Environment(AppModel.self) private var model
    let router: DashboardRouter

    var body: some View {
        HStack(alignment: .top, spacing: 48) {
            SensorList(session: model.sensorSession, router: router).frame(maxWidth: .infinity, alignment: .leading)
            HardwareColumn(live: router.systemSession).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, PanoramaLayout.margin)
        .padding(.top, 20)
    }
}

// MARK: - Sensors

/// Every temperature this Mac reports, hottest first, on the same scale. A
/// press opens the last minutes of one of them.
private struct SensorList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let session: SensorSessionModel
    let router: DashboardRouter
    @State private var query = ""
    @State private var showsAll = false
    @State private var openKey: String?
    /// Kept while the pointer is on the list, so a row never moves under it.
    @State private var order: [String] = []
    @State private var isReading = false
    @State private var sortedAt = Date.distantPast
    private static let limit = 15

    var body: some View {
        let sensors = sensors, unit = settings.temperatureUnit, stats = session.stats, pinned = settings.pinnedSensorKeys
        let isShort = !showsAll && query.isEmpty && sensors.count > Self.limit
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: session.readings.isEmpty ? LocalizedCopy.text("Sensors") : LocalizedCopy.format("%d sensors", session.readings.count)) {
                HStack(spacing: 6) {
                    SmallButton(LocalizedCopy.text("Name this Mac’s sensors"), action: addMac)
                        .accessibilityIdentifier("coder-add-mac")
                        .help(LocalizedCopy.text("Copies the list of this Mac’s sensors, without any personal data, and opens MacFan’s page on GitHub. Nothing is sent until you do it."))
                    SmallButton("CSV", action: exportCSV)
                        .accessibilityIdentifier("sensors-export")
                        .accessibilityLabel(LocalizedCopy.text("Export sensor session as CSV"))
                        .help(LocalizedCopy.text("Export sensor session as CSV"))
                }
            }
            if session.readings.isEmpty {
                Remark(LocalizedCopy.text("Waiting for temperature sensors")).frame(height: 32)
            } else {
                PixelSearchField(prompt: LocalizedCopy.text("Search sensors or SMC keys"), query: $query, identifier: "sensors-search").padding(.vertical, 6)
                SensorScale()
                if sensors.isEmpty { Remark(LocalizedCopy.text("No sensor has this name.")).frame(height: 32) }
                VStack(spacing: 0) {
                    ForEach(isShort ? Array(sensors.prefix(Self.limit)) : sensors) { sensor in
                        Button { openKey = openKey == sensor.key ? nil : sensor.key } label: {
                            SensorRow(sensor: sensor, stats: stats[sensor.key], unit: unit, isPinned: pinned.contains(sensor.key), isOpen: openKey == sensor.key)
                        }
                        .buttonStyle(RowButtonStyle())
                        .accessibilityIdentifier("sensor-\(sensor.key)")
                        .accessibilityValue("\(unit.degreesWithUnit(sensor.celsius)), \(LocalizedCopy.text(openKey == sensor.key ? "Expanded" : "Collapsed"))")
                        if openKey == sensor.key { SensorDetail(sensor: sensor, session: session) }
                    }
                }
                .onHover { isReading = $0 }
                if sensors.count > Self.limit, query.isEmpty {
                    SmallButton(showsAll ? LocalizedCopy.text("Show less") : LocalizedCopy.format("Show all %d", sensors.count)) { showsAll.toggle() }
                        .padding(.top, 8)
                        .accessibilityIdentifier("sensors-show-all")
                }
            }
        }
        .onChange(of: session.timestamp, initial: true) { sortIfQuiet() }
        .onChange(of: router.sensorKey, initial: true) { _, key in
            guard let key else { return }
            openKey = key
            showsAll = true
            router.sensorKey = nil
        }
    }

    private var sensors: [SensorReading] {
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return session.readings
            .filter {
                query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.key.localizedCaseInsensitiveContains(query)
                    || SensorCategory.classify($0).title.localizedCaseInsensitiveContains(query)
            }
            .sorted { (rank[$0.key] ?? .max, $0.key) < (rank[$1.key] ?? .max, $1.key) }
    }

    /// Ten seconds between two orders: often enough to be true, seldom enough
    /// to be read.
    private func sortIfQuiet() {
        let isNew = Set(order) != Set(session.readings.map(\.key))
        guard isNew || (!isReading && openKey == nil && Date.now.timeIntervalSince(sortedAt) > 10) else { return }
        order = session.readings.sorted { $0.celsius > $1.celsius }.map(\.key)
        sortedAt = .now
    }

    private func exportCSV() {
        let csv = SensorExport.csv(sensors: session.readings, stats: session.stats)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "MacFan-sensors.csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                MacFanHaptics.success()
                model.presentToast(LocalizedCopy.text("Sensor CSV saved"))
            } catch {
                model.presentToast(LocalizedCopy.text("Export failed"))
            }
        }
    }

    /// Copies this Mac's profile and opens the page where it is proposed to MacFan.
    private func addMac() {
        Task {
            let profile = await model.hardwareProfile()
            guard MacHardwareProfile.validate(profile), !profile.sensors.isEmpty,
                  let text = profile.json.flatMap({ String(data: $0, encoding: .utf8) }),
                  let page = profile.contributionURL(alreadyNamed: MacHardwareProfile.ofThisMac != nil) else {
                model.presentToast(LocalizedCopy.text("This Mac has no readable sensor to name"))
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            model.presentToast(LocalizedCopy.text("Copied. Paste it on the GitHub page"))
            NSWorkspace.shared.open(page)
        }
    }
}

/// From 35 to 105 degrees, the same for every row.
private enum SensorAxis {
    static let width: CGFloat = 200
    static let low = 35.0, high = 105.0

    static func x(_ celsius: Double) -> CGFloat {
        (width * CGFloat(min(1, max(0, (celsius - low) / (high - low)))) / 2).rounded() * 2
    }
}

private struct SensorScale: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Text(LocalizedCopy.text("Lowest and highest")).lineLimit(1).help(LocalizedCopy.text("Since MacFan started")).frame(maxWidth: .infinity, alignment: .leading)
            ZStack(alignment: .topLeading) {
                ForEach([40.0, 60, 80, 100], id: \.self) { celsius in
                    Text(settings.temperatureUnit.degrees(celsius)).fixedSize().frame(width: 40).offset(x: SensorAxis.x(celsius) - 20)
                }
            }
            .frame(width: SensorAxis.width, height: 16, alignment: .topLeading)
            Color.clear.frame(width: 58, height: 1)
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.label)
        .accessibilityHidden(true)
    }
}

private struct SensorRow: View {
    @Environment(\.pixelTheme) private var theme
    let sensor: SensorReading
    let stats: SensorSessionStats?
    let unit: TemperatureUnit
    let isPinned: Bool
    let isOpen: Bool

    private var name: some View { Text(sensor.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink) }

    var body: some View {
        let isHot = sensor.celsius >= ThermalEvents.hot, now = sensor.celsius, stats = stats, theme = theme
        HStack(spacing: 12) {
            // The key of the sensor is whole or absent.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    name
                    Text(verbatim: isPinned ? "\(sensor.key) · \(LocalizedCopy.text("compared"))" : sensor.key).font(.system(size: 12)).foregroundStyle(theme.label)
                }
                name
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            PixelDrawing { context, size in
                context.fill(Path(CGRect(x: 0, y: size.height / 2 - 1, width: size.width, height: 2)), color: theme.track)
                if let stats {
                    let left = SensorAxis.x(stats.minimum), right = max(left + 2, SensorAxis.x(stats.maximum))
                    context.fill(Path(CGRect(x: left, y: size.height / 2 - 3, width: right - left, height: 6)), color: theme.label.opacity(0.55))
                }
                context.fill(Path(CGRect(x: max(0, SensorAxis.x(now) - 2), y: 0, width: 4, height: size.height)), color: isHot ? theme.accent : theme.ink)
            }
            .frame(width: SensorAxis.width, height: 14)
            .accessibilityHidden(true)
            Figure(unit.degrees(now), color: isHot ? theme.accent : nil).frame(width: 58, alignment: .trailing)
        }
        .frame(height: 32)
        .overlay(alignment: .bottom) { if isOpen { theme.ink.frame(height: 2) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sensor.name)
        .accessibilityValue(unit.degreesWithUnit(now))
    }
}

/// The last minutes of a sensor, next to the ones it is compared with.
private struct SensorDetail: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let sensor: SensorReading
    let session: SensorSessionModel

    var body: some View {
        let unit = settings.temperatureUnit, trail = session.trails[sensor.key] ?? SensorTrail(), stats = session.stats[sensor.key]
        let isPinned = settings.pinnedSensorKeys.contains(sensor.key)
        VStack(alignment: .leading, spacing: 12) {
            SensorChart(series: series, unit: unit).frame(height: 132)
            HStack(alignment: .top, spacing: 16) {
                value(LocalizedCopy.text("Minimum"), stats.map { unit.degrees($0.minimum) })
                value(LocalizedCopy.text("Average"), stats.map { unit.degrees($0.average) })
                value(LocalizedCopy.text("Maximum"), stats.map { unit.degrees($0.maximum) })
                value(LocalizedCopy.text("Observed"), Readout.duration(trail.duration))
                Spacer(minLength: 0)
                SmallButton(LocalizedCopy.text(isPinned ? "Stop comparing" : "Compare"), isSelected: isPinned) {
                    settings.togglePinned(sensor.key)
                    MacFanHaptics.tick()
                }
                .disabled(!isPinned && settings.pinnedSensorKeys.count >= 2)
                .help(LocalizedCopy.text("Keeps this sensor in every chart. Two at most."))
                .accessibilityIdentifier("sensor-compare")
                SmallButton(LocalizedCopy.text("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("\(sensor.name) (\(sensor.key)): \(unit.degreesWithUnit(sensor.celsius))", forType: .string)
                    MacFanHaptics.success()
                }
            }
        }
        .padding(.vertical, 14)
    }

    private var series: [SensorChart.Series] {
        let compared = session.readings
            .filter { settings.pinnedSensorKeys.contains($0.key) && $0.key != sensor.key }
            .sorted { $0.key < $1.key }
        return ([sensor] + compared.prefix(2)).compactMap { reading in
            session.trails[reading.key].map { SensorChart.Series(name: reading.name, points: $0.points) }
        }
    }

    private func value(_ name: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Figure(value ?? "—")
            Text(name).font(.system(size: 12)).foregroundStyle(theme.label)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Up to three curves on one scale. They differ by their dashes, not only by
/// their strength, and the pointer reads all of them.
private struct SensorChart: View {
    struct Series: Equatable {
        let name: String
        let points: [SensorTrailPoint]
    }

    @Environment(\.pixelTheme) private var theme
    let series: [Series]
    let unit: TemperatureUnit
    @State private var pointer: Double?
    private static let dashes: [PixelTrace.Dash?] = [nil, .init(on: 3, off: 2), .init(on: 1, off: 2)]

    var body: some View {
        let points = series.flatMap(\.points), values = points.map(\.celsius)
        if let first = points.map(\.timestamp).min(), let last = points.map(\.timestamp).max(), last > first,
           let least = values.min(), let most = values.max() {
            let low = ((least - 3) / 5).rounded(.down) * 5, high = max(low + 15, ((most + 3) / 5).rounded(.up) * 5)
            let date = pointer.map { first.addingTimeInterval(last.timeIntervalSince(first) * $0) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    ForEach(Array(series.enumerated()), id: \.offset) { index, item in
                        HStack(spacing: 6) {
                            swatch(index)
                            Text(item.name)
                            if let date, let point = Self.nearest(to: date, in: item.points) { Text(unit.degrees(point.celsius)).fontWeight(.semibold).foregroundStyle(theme.ink) }
                        }
                    }
                    Spacer(minLength: 0)
                    Text(date.map { Readout.time($0) } ?? "\(unit.degrees(low)) – \(unit.degrees(high))").monospacedDigit()
                }
                .font(.system(size: 12))
                .foregroundStyle(theme.label)
                .lineLimit(1)
                plot(first: first, last: last, low: low, high: high, date: date)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LocalizedCopy.text("Sensor temperature comparison"))
            .accessibilityValue(series.map { "\($0.name) \($0.points.last.map { unit.degreesWithUnit($0.celsius) } ?? LocalizedCopy.text("No reading"))" }.joined(separator: ", "))
        } else {
            Remark(LocalizedCopy.text("The curve starts with the next readings."))
        }
    }

    private func swatch(_ index: Int) -> some View {
        let ink = theme.ink
        return PixelDrawing { context, size in
            context.fill(.pixelLine([CGPoint(x: 0, y: 3), CGPoint(x: size.width - 2, y: 3)], dash: Self.dashes[index % 3]), color: ink)
        }
        .frame(width: 18, height: 6)
    }

    private func plot(first: Date, last: Date, low: Double, high: Double, date: Date?) -> some View {
        let series = series, theme = theme, span = last.timeIntervalSince(first), dashes = Self.dashes
        return PixelDrawing { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), color: theme.raised)
            func place(_ point: SensorTrailPoint) -> CGPoint {
                CGPoint(
                    x: (size.width - 2) * point.timestamp.timeIntervalSince(first) / span,
                    y: (size.height - 2) * (1 - (point.celsius - low) / (high - low))
                )
            }
            for (index, item) in series.enumerated().reversed() {
                let ink = index == 0 ? theme.ink : theme.label
                var run: [CGPoint] = [], previous: Date?
                for point in item.points {
                    // A hole stays a hole.
                    if let previous, point.timestamp.timeIntervalSince(previous) > 20 {
                        context.fill(.pixelLine(run, dash: dashes[index % 3]), color: ink)
                        run = []
                    }
                    run.append(place(point))
                    previous = point.timestamp
                }
                context.fill(.pixelLine(run, dash: dashes[index % 3]), color: ink)
            }
            if let date {
                context.fill(Path(CGRect(x: (size.width * date.timeIntervalSince(first) / span).rounded(), y: 0, width: 2, height: size.height)), color: theme.accent)
            }
        }
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    pointer = if case .active(let point) = phase { Double(min(1, max(0, point.x / max(1, proxy.size.width)))) } else { nil }
                }
            }
        }
    }

    private static func nearest(to date: Date, in points: [SensorTrailPoint]) -> SensorTrailPoint? {
        points.min { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }
            .flatMap { abs($0.timestamp.timeIntervalSince(date)) <= 20 ? $0 : nil }
    }
}

/// A field with its own prompt, since the system paints one in a grey that no
/// style chose.
struct PixelSearchField: View {
    @Environment(\.pixelTheme) private var theme
    let prompt: String
    @Binding var query: String
    let identifier: String

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(theme.ink)
                .overlay(alignment: .leading) {
                    if query.isEmpty { Text(prompt).font(.system(size: 13)).foregroundStyle(theme.label).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
                }
                .accessibilityLabel(prompt)
                .accessibilityIdentifier(identifier)
            if !query.isEmpty {
                Button { query = "" } label: { Text(verbatim: "×").font(.system(size: 15, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.label)
                    .accessibilityLabel(LocalizedCopy.text("Clear search"))
                    .accessibilityIdentifier("\(identifier)-clear")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(theme.raised)
        .overlay(alignment: .bottom) { theme.label.frame(height: 2) }
    }
}

// MARK: - Hardware

private struct HardwareColumn: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let live: SystemUsageViewModel

    var body: some View {
        let usage = live.usage
        VStack(alignment: .leading, spacing: 32) {
            if !thermal.snapshot.fans.isEmpty { FansBlock() }
            Cores(percents: usage?.perCorePercent ?? [])
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(LocalizedCopy.text("Memory, disk, network"))
                level(LocalizedCopy.text("Memory"), usage.map { ($0.memoryUsedBytes, $0.memoryTotalBytes) }, count: Readout.bytes)
                if let swap = usage?.swapUsedBytes, swap > 0 { line(LocalizedCopy.text("Swap on disk"), Readout.bytes(swap)) }
                level(LocalizedCopy.text("Disk"), usage.flatMap { $0.diskTotalBytes > 0 ? ($0.diskUsedBytes, $0.diskTotalBytes) : nil }, count: Readout.storage)
                line(LocalizedCopy.text("Received"), usage?.networkReceivedKBps.map { Readout.rate(kilobytesPerSecond: $0) })
                line(LocalizedCopy.text("Sent"), usage?.networkSentKBps.map { Readout.rate(kilobytesPerSecond: $0) })
            }
            if let usage, let percent = usage.batteryPercent { BatteryBlock(usage: usage, percent: percent) }
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(LocalizedCopy.text("This Mac"))
                VStack(alignment: .leading, spacing: 3) {
                    Text(MacSpecs.current.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(MacSpecs.current.summary).font(.system(size: 13)).foregroundStyle(theme.label)
                }
                .accessibilityElement(children: .combine)
                HStack {
                    Text(LocalizedCopy.text("Thermal pressure")).foregroundStyle(theme.label)
                    Spacer(minLength: 8)
                    Text(ThermalStatusCopy.pressure(thermalStateRaw: thermal.pressureLevel)).fontWeight(.semibold).foregroundStyle(theme.ink)
                }
                .font(.system(size: 13))
                .frame(height: 20)
                .accessibilityElement(children: .combine)
                line(LocalizedCopy.text("Awake for"), usage.map { .init(value: Readout.duration($0.uptime), unit: "") })
                line(LocalizedCopy.text("Load average"), usage.map { .init(value: Readout.decimal($0.loadAverage), unit: "") })
            }
        }
    }

    private func level(_ name: String, _ bytes: (used: UInt64, total: UInt64)?, count: (UInt64, Locale) -> Readout.Quantity) -> some View {
        let used = bytes.map { count($0.used, LocalizedCopy.locale) }, total = bytes.map { count($0.total, LocalizedCopy.locale).text }
        return VStack(alignment: .leading, spacing: 8) {
            line(name, used, note: total.map { LocalizedCopy.format("of %@", $0) })
            LevelBar(share: bytes.map { Double($0.used) / Double(max(1, $0.total)) } ?? 0)
        }
    }

    private func line(_ name: String, _ value: Readout.Quantity?, note: String? = nil) -> some View {
        HardwareLine(name: name, value: value?.value ?? "—", unit: [value?.unit, note].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " "))
    }
}

/// Each fan: how fast it turns, between which limits, and what was asked of it.
private struct FansBlock: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(LocalizedCopy.text("Fans"))
            ForEach(thermal.snapshot.fans) { fan in
                VStack(alignment: .leading, spacing: 8) {
                    HardwareLine(name: fan.name, value: Readout.grouped(fan.actualRPM, step: 10), unit: LocalizedCopy.text("RPM"))
                    LevelBar(share: fan.share)
                    Text(limits(fan)).font(.system(size: 12)).monospacedDigit().foregroundStyle(theme.label)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("mac-fan-\(fan.id)")
            }
        }
    }

    private func limits(_ fan: FanReading) -> String {
        let range = LocalizedCopy.format("%@ to %@", Readout.grouped(fan.minimumRPM, step: 1), Readout.rpm(fan.maximumRPM))
        guard let asked = control.appliedTargets[fan.id] ?? fan.firmwareTargetRPM else { return range }
        let speed = Readout.grouped(asked, step: 10)
        return range + " · " + (control.appliedTargets[fan.id] == nil ? LocalizedCopy.format("macOS asks for %@", speed) : LocalizedCopy.format("MacFan asks for %@", speed))
    }
}

private struct HardwareLine: View {
    @Environment(\.pixelTheme) private var theme
    let name: String
    let value: String
    var unit = ""
    var color: Color?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).font(.system(size: 13)).foregroundStyle(theme.label).lineLimit(1)
            Spacer(minLength: 8)
            Figure(value, unit: unit, color: color)
        }
        .frame(height: 20)
        .accessibilityElement(children: .combine)
    }
}

/// One column for each core. Performance cores are wide, efficiency cores narrow.
private struct Cores: View {
    @Environment(\.pixelTheme) private var theme
    let percents: [Double]
    private static let height: CGFloat = 60

    var body: some View {
        let specs = MacSpecs.current, percents = percents, theme = theme
        // The system lists the efficiency cores first.
        let efficiency = percents.count == specs.cpuPCores + specs.cpuECores ? specs.cpuECores : 0
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(percents.isEmpty ? LocalizedCopy.text("Cores") : LocalizedCopy.format("Load of the %d cores", percents.count))
            PixelDrawing { context, size in
                guard !percents.isEmpty else { return }
                let wide = CGFloat(percents.count - efficiency), narrow = CGFloat(efficiency), gap: CGFloat = 4
                let unit = (size.width - gap * CGFloat(percents.count - 1)) / (wide * 2 + narrow)
                var place: CGFloat = 0
                for (index, percent) in percents.enumerated() {
                    // Rounded where they stand, so the last one ends at the margin.
                    let share = index < efficiency ? unit : unit * 2, x = place.rounded(), width = (place + share).rounded() - x
                    let height = max(2, (size.height * CGFloat(min(100, max(0, percent)) / 100) / 2).rounded() * 2)
                    context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), color: theme.raised)
                    context.fill(Path(CGRect(x: x, y: size.height - height, width: width, height: height)), color: theme.ink)
                    place += share + gap
                }
            }
            .frame(height: Self.height)
            .accessibilityElement()
            .accessibilityLabel(LocalizedCopy.text("Load of each core"))
            .accessibilityValue(percents.map { Readout.percent($0) }.joined(separator: ", "))
            Text(caption(specs, efficiency)).font(.system(size: 12)).foregroundStyle(theme.label)
        }
    }

    private func caption(_ specs: MacSpecs, _ efficiency: Int) -> String {
        efficiency > 0
            ? LocalizedCopy.format("%d efficiency, narrow · %d performance, wide", efficiency, specs.cpuPCores)
            : specs.coreLabel
    }
}

/// Twenty cells of five percent, and what the battery says about itself.
private struct BatteryBlock: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let usage: SystemUsage
    let percent: Double

    var body: some View {
        let theme = theme, filled = Int((percent / 5).rounded())
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: LocalizedCopy.text("Battery")) {
                Text(usage.batteryFlowState.title).font(.system(size: 13)).foregroundStyle(theme.label).lineLimit(1)
            }
            HStack(spacing: 14) {
                PixelDrawing { context, size in
                    let pitch = (size.width / 20).rounded(.down)
                    for cell in 0..<20 {
                        context.fill(Path(CGRect(x: CGFloat(cell) * pitch, y: 0, width: pitch - 3, height: size.height)), color: cell < filled ? theme.ink : theme.track)
                    }
                }
                .frame(height: 16)
                Figure("\(Int(percent.rounded()))", unit: "%")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LocalizedCopy.format("Battery charge %d percent, %@", Int(percent.rounded()), usage.batteryFlowState.title))
            HardwareLine(name: LocalizedCopy.text(usage.batteryFlowState == .charging ? "Full in" : "Time left"), value: usage.batteryMinutesRemaining.map { Readout.duration(TimeInterval($0 * 60)) } ?? "—")
            HardwareLine(name: LocalizedCopy.text("Battery flow"), value: usage.batterySignedWatts.map { Readout.signed($0) } ?? "—", unit: usage.batterySignedWatts == nil ? "" : "W")
                .help(LocalizedCopy.text("Current times voltage of the cells. Not what the wall gives."))
            HardwareLine(name: LocalizedCopy.text("Health"), value: usage.batteryHealthPercent.map { "\(Int($0.rounded()))" } ?? "—", unit: health)
            if let celsius = usage.batteryTempC { HardwareLine(name: LocalizedCopy.text("Temperature"), value: settings.temperatureUnit.degrees(celsius)) }
            if let watts = usage.batteryAdapterWatts { HardwareLine(name: LocalizedCopy.text("Adapter"), value: Readout.decimal(watts, digits: 0), unit: "W") }
        }
    }

    private var health: String {
        [usage.batteryHealthPercent == nil ? nil : "%", usage.batteryCycleCount.map { LocalizedCopy.format("%d cycles", $0) }].compactMap(\.self).joined(separator: " · ")
    }
}
