import SwiftUI

private struct PopoverVitals: Equatable {
    let cpuPercent: Int
    let gpuPercent: Int?
    let memoryPercent: Int

    init(_ usage: SystemUsage) {
        cpuPercent = Int(usage.cpuTotalPercent.rounded())
        gpuPercent = usage.gpuPercent.map { Int($0.rounded()) }
        memoryPercent = Int(usage.memoryPercent.rounded())
    }
}

/// The menu-bar surface answers one question at a glance: how is this Mac, and
/// why. The island carries the answer; everything below it is the evidence.
/// Every colour comes from the ramp of the current temperature.
struct PopoverView: View {
    /// Tall enough for three projects and both fans, and never taller than the
    /// screen: the evidence scrolls, the controls stay.
    static var size: NSSize {
        NSSize(width: 388, height: min(664, (NSScreen.main?.visibleFrame.height ?? 700) - 32))
    }

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var thermal: ThermalLiveState
    @EnvironmentObject private var control: ControlLiveState
    @EnvironmentObject private var coder: CoderLiveState
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onShowDashboard: (DashboardTab?) -> Void
    let onShowSettings: () -> Void
    let onQuit: () -> Void

    // Host load is sampled only while the popover is on screen: the .task
    // below is cancelled the moment it closes, so nothing polls in the menu bar.
    @State private var vitals: PopoverVitals?
    private let size = Self.size
    private let usageSampler = SystemUsageScheduler.shared

    private var model: AppModel { session.model }
    private var theme: PixelTheme { PixelTheme(mood: thermal.mood) }
    private var heating: [ProjectEnergyGroup] { ProjectEnergyGrouping.heating(coder.projectEnergy, limit: 3) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    IslandScene(memoryPercent: vitals.map { Double($0.memoryPercent) }, identifier: "popover")
                    Group {
                        vitalsRow
                        if settings.showPopoverTimeline {
                            PopoverThermalChart(samples: thermal.thermalTrail, liveTemperature: thermal.measuredCPUCelsius, unit: settings.temperatureUnit)
                                .frame(height: 44)
                        }
                        heatingList
                        portsRow
                        if settings.showPopoverFanBank { fanBank }
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.bottom, 10)
            }
            controls
        }
        .frame(width: size.width, height: size.height)
        .background(theme.ink)
        .overlay(alignment: .bottom) { toast }
        .environment(\.pixelTheme, theme)
        .preferredColorScheme(.dark)
        .task {
            // A real CPU delta (about 160 ms) instead of a first frame at 0%.
            vitals = PopoverVitals(await usageSampler.primedSample())
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                let next = PopoverVitals(await usageSampler.sample())
                if next != vitals { vitals = next }
            }
        }
    }

    // MARK: - Evidence

    private var vitalsRow: some View {
        Button { onShowDashboard(.machine) } label: {
            HStack(alignment: .top, spacing: 8) {
                vital("CPU", vitals.map { "\($0.cpuPercent)" }, "%")
                vital("GPU", vitals?.gpuPercent.map { "\($0)" }, "%")
                vital(LocalizedCopy.text("Memory"), vitals.map { "\($0.memoryPercent)" }, "%")
                vital(LocalizedCopy.text("Power"), coder.systemWatts.map { "\(Int($0.rounded()))" }, "W")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .help(LocalizedCopy.text("Open live System metrics"))
        .accessibilityIdentifier("popover-vitals")
    }

    private func vital(_ label: String, _ value: String?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).macFanCaption().foregroundStyle(theme.soft)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "—").font(.pixel(37)).foregroundStyle(theme.bright)
                if value != nil { Text(unit).font(.pixel(19)).foregroundStyle(theme.soft) }
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var heatingList: some View {
        VStack(alignment: .leading, spacing: 5) {
            sectionTitle(LocalizedCopy.text("Who is heating"))
            if heating.isEmpty {
                Text(LocalizedCopy.text(coder.projectEnergy.contains { $0.watts != nil } ? "Nothing stands out." : "Measuring…"))
                    .macFanCallout()
                    .foregroundStyle(theme.soft)
            }
            ForEach(heating) { group in
                HStack(spacing: 8) {
                    (Text(group.project).foregroundStyle(theme.bright)
                        + Text(verbatim: group.topProcess == group.project ? "" : "  \(group.topProcess)").foregroundStyle(theme.soft))
                        .macFanCallout()
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PixelBar(fraction: (group.watts ?? 0) / max(heating.first?.watts ?? 1, 0.1), tint: theme.mid, track: theme.low.opacity(0.5))
                        .frame(width: 92)
                    Text(LocalizedCopy.format("%.1f W", group.watts ?? 0))
                        .macFanCallout()
                        .monospacedDigit()
                        .foregroundStyle(theme.bright)
                        .frame(width: 48, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var portsRow: some View {
        HStack(spacing: 5) {
            sectionTitle(LocalizedCopy.text("Open ports"))
            Spacer(minLength: 4)
            if coder.listeningPorts.isEmpty {
                Text(LocalizedCopy.text("No local server is listening."))
                    .macFanCallout()
                    .foregroundStyle(theme.soft)
            } else {
                HStack(spacing: 5) {
                    ForEach(coder.listeningPorts.prefix(4)) { port in
                        Button { open(port) } label: {
                            Text(verbatim: ":\(port.port)")
                                .macFanCallout()
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .frame(height: 22)
                                .fixedSize()
                        }
                        .buttonStyle(PixelButtonStyle())
                        .help(port.opensInBrowser
                            ? LocalizedCopy.format("%@ · open in the browser", port.owner)
                            : LocalizedCopy.format("%@ · show in Machine", port.owner))
                        .accessibilityLabel(LocalizedCopy.format("Port %@, %@", String(port.port), port.owner))
                    }
                    if coder.listeningPorts.count > 4 {
                        Button { onShowDashboard(.machine) } label: {
                            Text(verbatim: "+\(coder.listeningPorts.count - 4)")
                                .macFanCallout()
                                .padding(.horizontal, 6)
                                .frame(height: 22)
                                .fixedSize()
                        }
                        .buttonStyle(PixelButtonStyle())
                    }
                }
            }
        }
    }

    private var fanBank: some View {
        VStack(alignment: .leading, spacing: 5) {
            sectionTitle(LocalizedCopy.text("Fans"))
            if thermal.snapshot.fans.isEmpty {
                Text(LocalizedCopy.text("This Mac reports no fan."))
                    .macFanCallout()
                    .foregroundStyle(theme.soft)
            }
            ForEach(thermal.snapshot.fans) { fan in
                let speed = fan.actualRPM < 1 ? LocalizedCopy.text("Stopped") : Readout.rpm(fan.actualRPM)
                HStack(spacing: 8) {
                    Text(fan.name)
                        .foregroundStyle(theme.bright)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PixelBar(fraction: fan.normalizedActual, tint: theme.mid, track: theme.low.opacity(0.5))
                        .frame(width: 92)
                    Text(speed)
                        .monospacedDigit()
                        .foregroundStyle(theme.bright)
                        .frame(width: 76, alignment: .trailing)
                }
                .macFanCallout()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(fan.name)
                .accessibilityValue(speed)
                .accessibilityIdentifier("popover-fan-\(fan.id)")
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.pixel(19))
            .foregroundStyle(theme.soft)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Controls, always in reach

    private var controls: some View {
        VStack(spacing: 8) {
            statusLine.frame(height: 28)
            HStack(spacing: 6) {
                ForEach([FanMode.system, .smartBoost, .max, .expert]) { mode in modeButton(mode) }
            }
            footer.frame(height: 28)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.ink)
        .overlay(alignment: .top) { theme.low.frame(height: 2) }
    }

    @ViewBuilder
    private var statusLine: some View {
        if let until = control.coolBurstUntil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(until.timeIntervalSince(context.date)))
                let clock = String(format: "%d:%02d", remaining / 60, remaining % 60)
                HStack(spacing: 8) {
                    PixelGlyph(.burst, pixel: 1.5).foregroundStyle(theme.bright)
                    Text(LocalizedCopy.text("Cool Burst")).macFanCallout().foregroundStyle(theme.bright)
                    PixelBar(fraction: model.coolBurstFractionRemaining ?? 0, tint: theme.mid, track: theme.low.opacity(0.5))
                    Text(clock).macFanCallout().monospacedDigit().foregroundStyle(theme.bright)
                    smallButton(LocalizedCopy.text("Stop"), identifier: "popover-cool-burst-stop") { model.stopCoolBurst() }
                }
            }
        } else {
            HStack(spacing: 8) {
                if control.pendingMode != nil {
                    ProgressView().controlSize(.mini)
                } else {
                    PixelGlyph(control.keepCoolWaitsForHeat ? .snow : control.capability.pixelIcon, pixel: 1.5).foregroundStyle(theme.soft)
                }
                Text(statusText)
                    .macFanCallout()
                    .foregroundStyle(theme.soft)
                    .lineLimit(1)
                    .help(statusHelp)
                    .accessibilityIdentifier("popover-control-status")
                Spacer(minLength: 0)
                if control.capability.canAttemptControl {
                    smallButton(LocalizedCopy.text("Max for 10 min"), identifier: "popover-cool-burst") { model.startCoolBurst() }
                        .disabled(control.pendingMode != nil)
                        .accessibilityLabel(LocalizedCopy.text("Start a 10-minute Cool Burst"))
                } else if control.capability != .monitoring {
                    smallButton(LocalizedCopy.text("Set up"), identifier: "popover-set-up", action: onShowSettings)
                }
            }
        }
    }

    private var statusText: String {
        if let pending = control.pendingMode { return LocalizedCopy.format("Applying %@…", pending.uiTitle) }
        if control.keepCoolWaitsForHeat {
            return LocalizedCopy.format("Keep cool steps in at %@", settings.temperatureUnit.degreesWithUnit(SmartBoostPolicy.comfort.triggerCelsius))
        }
        switch control.capability {
        case .ready: return LocalizedCopy.text(control.activeMode == .system ? "macOS drives the fans" : "Back to Auto when MacFan quits")
        case .helperUnavailable: return LocalizedCopy.text("Reading only, fan control is not installed")
        case .firmwareLimited, .monitoring, .externalController: return control.capability.title
        }
    }

    private var statusHelp: String {
        [control.capability.detail, control.capability.howToFix].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func smallButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).macFanCallout().fixedSize().padding(.horizontal, 9).frame(height: 26)
        }
        .buttonStyle(PixelButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    private func modeButton(_ mode: FanMode) -> some View {
        let isLocked = mode != .system && !control.capability.canAttemptControl
        let isSelected = control.activeMode == mode
        return Button { activate(mode) } label: {
            VStack(spacing: 4) {
                PixelGlyph(isLocked ? .lock : mode.pixelIcon)
                Text(mode.uiTitle).macFanSubhead().lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
        }
        .buttonStyle(PixelButtonStyle(isSelected: isSelected))
        .disabled(mode != .system && control.pendingMode != nil)
        .help(isLocked ? statusHelp : mode.subtitle)
        .accessibilityHint(isLocked ? control.capability.howToFix : mode.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("popover-mode-\(mode.rawValue)")
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text(trend)
                .macFanCallout()
                .foregroundStyle(theme.soft)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button { onShowDashboard(nil) } label: {
                Text(LocalizedCopy.text("Dashboard")).macFanSubhead().padding(.horizontal, 10).frame(height: 28)
            }
            .buttonStyle(PixelButtonStyle())
            .accessibilityIdentifier("popover-dashboard")
            Button(action: onShowSettings) {
                PixelGlyph(.gear, pixel: 1.5).frame(width: 30, height: 28)
            }
            .buttonStyle(PixelButtonStyle())
            .accessibilityIdentifier("popover-settings")
            .accessibilityLabel(LocalizedCopy.text("Open MacFan settings"))
            Menu {
                Toggle(LocalizedCopy.text("Show heat curve"), isOn: $settings.showPopoverTimeline)
                Toggle(LocalizedCopy.text("Show fan details"), isOn: $settings.showPopoverFanBank)
                Divider()
                Button(LocalizedCopy.text("Quit MacFan"), action: onQuit)
            } label: {
                PixelGlyph(.more, pixel: 1.5).frame(width: 30, height: 28)
            }
            .menuStyle(.button)
            .buttonStyle(PixelButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityIdentifier("popover-more")
            .accessibilityLabel(LocalizedCopy.text("More MacFan actions"))
        }
    }

    @ViewBuilder
    private var toast: some View {
        ZStack {
            if let message = control.toast {
                Text(message)
                    .macFanCallout()
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.bright, in: PixelRect(6))
                    .padding(.horizontal, 18)
                    .padding(.bottom, 150)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: control.toast)
    }

    // MARK: - Rules

    /// "3° warmer · 12 min", measured on the kept trail.
    private var trend: String {
        guard let current = thermal.measuredCPUCelsius,
              let first = thermal.thermalTrail.first,
              let last = thermal.thermalTrail.last,
              let earlier = first.displayTemperatureCelsius else { return LocalizedCopy.text("Collecting trend") }
        let duration = last.timestamp.timeIntervalSince(first.timestamp)
        guard duration >= 60 else { return LocalizedCopy.text("Collecting trend") }
        let minutes = Int((duration / 60).rounded()), delta = current - earlier
        if abs(delta) < 1.5 { return LocalizedCopy.format("Steady · %d min", minutes) }
        let degrees = Int(abs(settings.temperatureUnit.convertDelta(delta)).rounded())
        return LocalizedCopy.format("%d° %@ · %d min", degrees, LocalizedCopy.text(delta > 0 ? "warmer" : "cooler"), minutes)
    }

    private func activate(_ mode: FanMode) {
        if mode == .expert, !control.isExpertUnlocked {
            onShowDashboard(nil)
            return
        }
        if mode != .system, !control.capability.canControl { model.forceCapabilityRefresh() }
        model.activate(mode)
    }

    private func open(_ port: ListeningPort) {
        guard port.opensInBrowser, let url = URL(string: "http://localhost:\(port.port)") else {
            onShowDashboard(.machine)
            return
        }
        NSWorkspace.shared.open(url)
    }
}

private struct PopoverTrailEntry: Equatable {
    let timestamp: Date
    let temperature: Double
}

private struct PopoverTrailPresentation: Equatable {
    let entries: [PopoverTrailEntry]
    let minimum: Double
    let maximum: Double
    let start: Date
    let end: Date
    let gapThreshold: TimeInterval
    let hoverTolerance: TimeInterval

    static func make(samples: [TelemetrySample], liveTemperature: Double?, capturedAt: Date) -> Self {
        var entries = samples.compactMap { sample in
            sample.displayTemperatureCelsius.map { PopoverTrailEntry(timestamp: sample.timestamp, temperature: $0) }
        }.sorted { $0.timestamp < $1.timestamp }
        // A synthetic live point is only needed before the first trail sample.
        // Capture its timestamp once at view construction so pointer movement
        // cannot mutate the chart's time domain.
        if entries.isEmpty, let liveTemperature {
            entries.append(PopoverTrailEntry(timestamp: capturedAt, temperature: liveTemperature))
        }
        let values = entries.map(\.temperature)
        let low = values.min() ?? 30
        let high = values.max() ?? 70
        let padding = max(4, (high - low) * 0.18)
        let first = entries.first?.timestamp ?? capturedAt
        let last = entries.last?.timestamp ?? first
        let gapThreshold: TimeInterval = 5 * 60
        let intervals = zip(entries, entries.dropFirst()).compactMap { previous, next -> TimeInterval? in
            let interval = next.timestamp.timeIntervalSince(previous.timestamp)
            return interval > 0 && interval <= gapThreshold ? interval : nil
        }.sorted()
        let medianInterval = intervals.isEmpty ? 5 : intervals[intervals.count / 2]
        return Self(
            entries: entries,
            minimum: max(15, low - padding),
            maximum: max(low + 10, high + padding),
            start: first,
            end: max(last, first.addingTimeInterval(1)),
            gapThreshold: gapThreshold,
            hoverTolerance: min(45, max(8, medianInterval * 2.5))
        )
    }
}

private struct PopoverThermalChart: View {
    let samples: [TelemetrySample]
    let liveTemperature: Double?
    let unit: TemperatureUnit
    private let presentation: PopoverTrailPresentation
    @Environment(\.pixelTheme) private var theme
    @State private var inspectedDate: Date?

    init(samples: [TelemetrySample], liveTemperature: Double?, unit: TemperatureUnit) {
        self.samples = samples
        self.liveTemperature = liveTemperature
        self.unit = unit
        presentation = .make(samples: samples, liveTemperature: liveTemperature, capturedAt: .now)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PopoverTrailCanvas(data: presentation, tint: theme.soft)
                .equatable()
            PopoverTrailCrosshair(data: presentation, date: inspectedDate, tint: theme.bright)
            GeometryReader { proxy in
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .ended:
                            inspectedDate = nil
                        case .active(let point):
                            updateInspection(x: point.x, width: proxy.size.width)
                        }
                    }
            }
            if let inspectedDate,
               let entry = nearestPopoverEntry(to: inspectedDate, in: presentation.entries, tolerance: presentation.hoverTolerance) {
                Text("\(Readout.time(entry.timestamp)) · \(unit.degreesWithUnit(entry.temperature))")
                    .macFanInspectionPill()
                    .padding(5)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .background(theme.low.opacity(0.35), in: PixelRect(4))
        .clipShape(PixelRect(4))
        .animation(MacFanMetrics.springFast, value: inspectedDate != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LocalizedCopy.text("CPU temperature trend"))
        .accessibilityValue(presentation.entries.isEmpty ? LocalizedCopy.text("No samples yet") : LocalizedCopy.format("%d timestamped samples", presentation.entries.count))
    }

    private func updateInspection(x: CGFloat, width: CGFloat) {
        guard !presentation.entries.isEmpty else {
            inspectedDate = nil
            return
        }
        let plotWidth = max(width - 8, 1)
        let fraction = min(max((x - 4) / plotWidth, 0), 1)
        let proposed = presentation.start.addingTimeInterval(presentation.end.timeIntervalSince(presentation.start) * Double(fraction))
        let next = nearestPopoverEntry(
            to: proposed,
            in: presentation.entries,
            tolerance: presentation.hoverTolerance
        )?.timestamp
        if next != inspectedDate { inspectedDate = next }
    }
}

private struct PopoverTrailCanvas: View, Equatable {
    let data: PopoverTrailPresentation
    let tint: Color

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            guard !data.entries.isEmpty else {
                let txt = Text(LocalizedCopy.text("Collecting history"))
                    .font(.macFanChartTick) // canvas draw requires Text + .font (not View modifier chain)
                    .foregroundStyle(Color.macFanMuted)
                context.draw(txt, at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }
            let plot = CGRect(x: 4, y: 5, width: max(size.width - 8, 1), height: max(size.height - 10, 1))
            let span = max(data.end.timeIntervalSince(data.start), 1)
            let domain = max(data.maximum - data.minimum, 1)
            func point(_ entry: PopoverTrailEntry) -> CGPoint {
                CGPoint(
                    x: plot.minX + CGFloat(entry.timestamp.timeIntervalSince(data.start) / span) * plot.width,
                    y: plot.maxY - CGFloat((entry.temperature - data.minimum) / domain) * plot.height
                )
            }

            var runs: [[PopoverTrailEntry]] = []
            var current: [PopoverTrailEntry] = []
            var previousTimestamp: Date?
            for entry in data.entries {
                if let previousTimestamp, entry.timestamp.timeIntervalSince(previousTimestamp) > data.gapThreshold {
                    if !current.isEmpty { runs.append(current) }
                    current = []
                }
                current.append(entry)
                previousTimestamp = entry.timestamp
            }
            if !current.isEmpty { runs.append(current) }

            for run in runs {
                context.fill(.pixelArea(run.map(point), to: plot.maxY), with: .color(tint.opacity(0.18)))
                context.fill(.pixelLine(run.map(point)), with: .color(tint))
            }
            if let lastEntry = data.entries.last {
                let p = point(lastEntry)
                context.fill(.pixelDot(at: p), with: .color(tint))
            }
        }
    }
}

private struct PopoverTrailCrosshair: View {
    let data: PopoverTrailPresentation
    let date: Date?
    let tint: Color

    var body: some View {
        Canvas { context, size in
            guard let date,
                  let entry = nearestPopoverEntry(to: date, in: data.entries, tolerance: data.hoverTolerance) else { return }
            let plot = CGRect(x: 4, y: 5, width: max(size.width - 8, 1), height: max(size.height - 10, 1))
            let span = max(data.end.timeIntervalSince(data.start), 1)
            let domain = max(data.maximum - data.minimum, 1)
            let x = plot.minX + CGFloat(entry.timestamp.timeIntervalSince(data.start) / span) * plot.width
            let y = plot.maxY - CGFloat((entry.temperature - data.minimum) / domain) * plot.height
            var rule = Path()
            rule.move(to: CGPoint(x: x, y: plot.minY))
            rule.addLine(to: CGPoint(x: x, y: plot.maxY))
            context.stroke(rule, with: .color(Color.macFanPrimary.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            context.fill(
                .pixelDot(at: CGPoint(x: x, y: y), size: 8),
                with: .color(tint)
            )
        }
        .allowsHitTesting(false)
    }
}

private func nearestPopoverEntry(
    to date: Date,
    in entries: [PopoverTrailEntry],
    tolerance: TimeInterval
) -> PopoverTrailEntry? {
    guard !entries.isEmpty else { return nil }
    var lower = 0
    var upper = entries.count
    while lower < upper {
        let middle = (lower + upper) / 2
        if entries[middle].timestamp < date { lower = middle + 1 } else { upper = middle }
    }
    let nearest = [lower - 1, lower]
        .filter { entries.indices.contains($0) }
        .min { abs(entries[$0].timestamp.timeIntervalSince(date)) < abs(entries[$1].timestamp.timeIntervalSince(date)) }
        .map { entries[$0] }
    return nearest.flatMap { abs($0.timestamp.timeIntervalSince(date)) <= tolerance ? $0 : nil }
}
