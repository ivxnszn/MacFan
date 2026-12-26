import SwiftUI

private struct BatteryPresentation: Equatable {
    let percent: Double
    let flowState: BatteryFlowState
    let onExternalPower: Bool?
    let sampledAt: Date?
    let minutesRemaining: Int?
    let watts: Double?
    let signedWatts: Double?
    let healthPercent: Double?
    let cycleCount: Int?
    let adapterWatts: Double?
    let temperatureCelsius: Double?
    let currentMilliamps: Double?
    let voltageMillivolts: Double?

    init?(usage: SystemUsage?) {
        guard let usage, let percent = usage.batteryPercent else { return nil }
        self.percent = min(max(percent, 0), 100)
        flowState = usage.batteryFlowState
        onExternalPower = usage.batteryOnExternalPower
        sampledAt = usage.batterySampledAt
        minutesRemaining = usage.batteryMinutesRemaining
        watts = usage.batteryWatts
        signedWatts = usage.batterySignedWatts
        healthPercent = usage.batteryHealthPercent
        cycleCount = usage.batteryCycleCount
        adapterWatts = usage.batteryAdapterWatts
        temperatureCelsius = usage.batteryTempC
        currentMilliamps = usage.batteryCurrentMA
        voltageMillivolts = usage.batteryVoltageMV
    }
}

/// Absent on a Mac without a battery: there is nothing to wait for.
struct BatteryView: View {
    let viewModel: SystemUsageViewModel
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if let battery = BatteryPresentation(usage: viewModel.usage) {
            BatteryWorkspace(battery: battery, history: viewModel.batteryHistory, temperatureUnit: settings.temperatureUnit)
                .equatable()
        }
    }
}

private enum BatteryDetail: String, Hashable {
    case time
    case power
    case health
    case temperature

    var title: String {
        switch self {
        case .time: LocalizedCopy.text("Visible-session history")
        case .power: LocalizedCopy.text("Power flow")
        case .health: LocalizedCopy.text("Battery health")
        case .temperature: LocalizedCopy.text("Temperature")
        }
    }

    var icon: String {
        switch self {
        case .time: "chart.xyaxis.line"
        case .power: "bolt.horizontal.fill"
        case .health: "heart.text.square"
        case .temperature: "thermometer.medium"
        }
    }
}

private enum BatteryFocus: Hashable {
    case metric(BatteryDetail)
    case detail(BatteryDetail)
}

private struct BatteryWorkspace: View, Equatable {
    let battery: BatteryPresentation
    let history: [BatterySessionPoint]
    let temperatureUnit: TemperatureUnit
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var detail: BatteryDetail?
    @AccessibilityFocusState private var accessibilityFocus: BatteryFocus?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.battery == rhs.battery && lhs.history == rhs.history && lhs.temperatureUnit == rhs.temperatureUnit
    }

    private var displayPercent: Int { Int(battery.percent.rounded()) }
    private var isCharging: Bool { battery.flowState == .charging }
    private var batterySymbol: String {
        switch battery.percent {
        case ..<25: return "battery.25"
        case ..<50: return "battery.50"
        case ..<75: return "battery.75"
        default: return "battery.100"
        }
    }
    private var accent: Color {
        if isCharging { return .macFanMint }
        if battery.percent <= 15 { return .macFanCoral }
        if battery.percent <= 30 { return .macFanAmberLight }
        return .macFanIndigo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
            hero
            if let detail {
                depthPanel(detail)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            Text(LocalizedCopy.text("Measured locally from macOS. Battery sampling stops when the dashboard closes."))
                .macFanCaption()
                .foregroundStyle(Color.macFanMuted)
                .padding(.horizontal, 2)
        }
        .onExitCommand { closeDetail() }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 9) {
                Image(systemName: batterySymbol)
                    .macFanHeadline()
                    .foregroundStyle(accent)
                Text(LocalizedCopy.text("Battery")).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                Text(battery.flowState.title)
                    .macFanCaption()
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .frame(height: 23)
                    .background(accent.opacity(0.12), in: PixelRect(4))
                Spacer()
                LiveDot(color: accent)
                Text(LocalizedCopy.text("Live")).macFanCaption().foregroundStyle(Color.macFanSecondary)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 28) { batteryGraphic; primaryReading }
                VStack(alignment: .leading, spacing: 14) { batteryGraphic; primaryReading }
            }

            Divider().overlay(Color.white.opacity(0.07))
            HStack(spacing: 8) {
                metric(.time, title: LocalizedCopy.text("Remaining"), value: remainingText, detail: remainingDetail, tint: .macFanBlue)
                metric(.power, title: LocalizedCopy.text("Battery flow"), value: signedWattsText, detail: flowDetail, tint: isCharging ? .macFanMint : .macFanVioletLight)
                metric(.health, title: LocalizedCopy.text("Health"), value: healthText, detail: healthDetail, tint: healthTint)
                metric(.temperature, title: LocalizedCopy.text("Temperature"), value: temperatureText, detail: temperatureDetail, tint: temperatureTint)
            }
        }
        .padding(18)
        .macFanCard(padding: 0, radius: 18)
    }

    private var batteryGraphic: some View {
        BatteryLevelGraphic(percent: battery.percent, tint: accent)
        .frame(minWidth: 220, idealWidth: 270, maxWidth: 330, minHeight: 116, idealHeight: 130, maxHeight: 132)
        .accessibilityLabel(LocalizedCopy.format("Battery charge %d percent, %@", displayPercent, battery.flowState.title))
    }

    private var primaryReading: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Text("\(displayPercent)")
                    .macFanNumber(50, weight: .semibold)
                    .foregroundStyle(Color.macFanPrimary)
                    .macFanLiveNumberTransition()
                Text("%").macFanNumber(18, weight: .medium).foregroundStyle(Color.macFanSecondary)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: displayPercent)
            Text(battery.flowState.title).macFanTitle2().foregroundStyle(accent)
            Text(stateDetail).macFanCallout().foregroundStyle(Color.macFanSecondary)
            if history.count > 1 {
                BatteryLevelTrail(values: history.map(\.percent), tint: accent)
                    .frame(minWidth: 0, idealWidth: 230, maxWidth: 300, minHeight: 38, maxHeight: 38)
            }
        }
        .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ kind: BatteryDetail, title: String, value: String, detail subtitle: String, tint: Color) -> some View {
        Button {
            let isClosing = detail == kind
            if reduceMotion { detail = isClosing ? nil : kind }
            else {
                withAnimation(.easeOut(duration: 0.16)) { detail = isClosing ? nil : kind }
            }
            accessibilityFocus = isClosing ? .metric(kind) : .detail(kind)
            MacFanHaptics.tick()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title).macFanCaption().foregroundStyle(Color.macFanMuted)
                    Spacer()
                    Image(systemName: detail == kind ? "chevron.up" : "chevron.right")
                        .macFanChartTick().foregroundStyle(detail == kind ? tint : Color.macFanMuted)
                }
                Text(value).macFanNumber(18, weight: .semibold).foregroundStyle(tint).macFanLiveNumberTransition()
                Text(subtitle).macFanCaption().foregroundStyle(Color.macFanSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .padding(11)
            .background(Color.white.opacity(detail == kind ? 0.055 : 0.025), in: PixelRect(11))
            .overlay {
                PixelRect(11)
                    .strokeBorder(detail == kind ? tint.opacity(0.35) : Color.white.opacity(0.05), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .accessibilityIdentifier("battery-metric-\(kind.rawValue)")
        .accessibilityValue(detail == kind ? LocalizedCopy.text("Expanded") : LocalizedCopy.text("Collapsed"))
        .accessibilityFocused($accessibilityFocus, equals: .metric(kind))
    }

    private func depthPanel(_ selected: BatteryDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: selected.icon)
                    .macFanHeadline().foregroundStyle(accent)
                    .frame(width: 32, height: 32)
                    .background(accent.opacity(0.11), in: PixelRect(9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(selected.title).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                    Text(detailSubtitle(selected)).macFanCallout().foregroundStyle(Color.macFanSecondary)
                }
                Spacer()
                Button(LocalizedCopy.text("Done"), action: closeDetail)
                    .buttonStyle(MacFanPressableStyle(pressedScale: 0.97))
                    .macFanSubhead().foregroundStyle(Color.macFanBlue)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(Color.macFanBlue.opacity(0.10), in: PixelRect(4))
                    .keyboardShortcut(.cancelAction)
            }
            Divider().overlay(Color.white.opacity(0.06))
            detailContent(selected)
        }
        .padding(16)
        .macFanCard(padding: 0, radius: 15)
        .accessibilityIdentifier("battery-detail-\(selected.rawValue)")
        .accessibilityFocused($accessibilityFocus, equals: .detail(selected))
    }

    @ViewBuilder
    private func detailContent(_ selected: BatteryDetail) -> some View {
        switch selected {
        case .time:
            BatterySessionChart(points: history, tint: accent)
                .frame(height: 142)
            HStack {
                BatteryTechnicalMetric(title: LocalizedCopy.text("Observed"), value: observedDuration)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Samples"), value: "\(history.count)")
                BatteryTechnicalMetric(title: LocalizedCopy.text("Session change"), value: sessionChange)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Estimated rate"), value: sessionRate)
            }
        case .power:
            HStack {
                BatteryTechnicalMetric(title: LocalizedCopy.text("Battery flow"), value: signedWattsText)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Current magnitude"), value: currentText)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Cell voltage"), value: voltageText)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Adapter rating"), value: adapterText)
            }
            Text(LocalizedCopy.text("Battery flow is the cell-side estimate current × voltage. Adapter rating is hardware capability, not live wall consumption."))
                .macFanCaption().foregroundStyle(Color.macFanMuted)
        case .health:
            HStack {
                BatteryTechnicalMetric(title: LocalizedCopy.text("Capacity health"), value: healthText)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Cycle count"), value: battery.cycleCount.map(String.init) ?? LocalizedCopy.text("Not reported"))
                BatteryTechnicalMetric(title: LocalizedCopy.text("Charge level"), value: Readout.percent(Double(displayPercent)))
                BatteryTechnicalMetric(title: LocalizedCopy.text("Source"), value: battery.healthPercent == nil ? LocalizedCopy.text("Not reported") : LocalizedCopy.text("Capacity vs design"))
            }
            Text(LocalizedCopy.text("MacFan never substitutes charge level for battery health. If macOS does not expose capacity data, health remains unreported."))
                .macFanCaption().foregroundStyle(Color.macFanMuted)
        case .temperature:
            HStack {
                BatteryTechnicalMetric(title: LocalizedCopy.text("Current"), value: temperatureText)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Session low"), value: sessionMinimumTemperature)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Session high"), value: sessionMaximumTemperature)
                BatteryTechnicalMetric(title: LocalizedCopy.text("Assessment"), value: temperatureDetail)
            }
            Text(LocalizedCopy.text("Battery temperature is separate from CPU temperature and comes from AppleSmartBattery when available."))
                .macFanCaption().foregroundStyle(Color.macFanMuted)
        }
    }

    private func closeDetail() {
        guard let closingDetail = detail else { return }
        if reduceMotion { detail = nil }
        else { withAnimation(.easeOut(duration: 0.14)) { detail = nil } }
        accessibilityFocus = .metric(closingDetail)
    }

    private func detailSubtitle(_ selected: BatteryDetail) -> String {
        switch selected {
        case .time: LocalizedCopy.text("Timestamped samples from this visible session")
        case .power: LocalizedCopy.text("Direction, current, voltage, and adapter context")
        case .health: LocalizedCopy.text("Capacity-backed information only")
        case .temperature: LocalizedCopy.text("Current reading and visible-session range")
        }
    }

    private var stateDetail: String {
        if let minutes = battery.minutesRemaining, minutes > 0 {
            return isCharging ? LocalizedCopy.format("About %@ until full", Readout.duration(TimeInterval(minutes * 60))) : LocalizedCopy.format("About %@ remaining", Readout.duration(TimeInterval(minutes * 60)))
        }
        switch battery.flowState {
        case .charging: return LocalizedCopy.text("Energy is flowing into the battery cell")
        case .discharging: return LocalizedCopy.text("Running from the internal battery")
        case .connectedIdle: return LocalizedCopy.text("Adapter connected; battery is not charging")
        case .unknown: return LocalizedCopy.text("Waiting for macOS power-source state")
        }
    }

    private var remainingText: String { battery.minutesRemaining.map { Readout.duration(TimeInterval($0 * 60)) } ?? "—" }
    private var remainingDetail: String { battery.minutesRemaining == nil ? LocalizedCopy.text("macOS has no estimate") : (isCharging ? LocalizedCopy.text("Until full") : LocalizedCopy.text("Estimated")) }
    private var signedWattsText: String {
        guard let watts = battery.signedWatts else { return "—" }
        if abs(watts) < 0.05 { return Readout.watts(0) }
        return "\(watts > 0 ? "+" : "−")\(Readout.watts(abs(watts)))"
    }
    private var flowDetail: String {
        switch battery.flowState {
        case .charging: LocalizedCopy.text("Into battery")
        case .discharging: LocalizedCopy.text("From battery")
        case .connectedIdle: LocalizedCopy.text("Adapter connected")
        case .unknown: LocalizedCopy.text("Direction unavailable")
        }
    }
    private var healthText: String { battery.healthPercent.map { Readout.percent($0) } ?? "—" }
    private var healthDetail: String { battery.healthPercent == nil ? LocalizedCopy.text("Not reported") : LocalizedCopy.text("Compared with new") }
    private var healthTint: Color {
        guard let health = battery.healthPercent else { return .macFanMuted }
        return health < 80 ? .macFanAmberLight : .macFanMint
    }
    private var temperatureText: String { battery.temperatureCelsius.map { temperatureUnit.degreesWithUnit($0) } ?? "—" }
    private var temperatureDetail: String {
        guard let temp = battery.temperatureCelsius else { return LocalizedCopy.text("Not reported") }
        if temp < 10 { return LocalizedCopy.text("Cold") }
        if temp < 35 { return LocalizedCopy.text("Normal") }
        if temp < 40 { return LocalizedCopy.text("Warm") }
        return LocalizedCopy.text("Hot")
    }
    private var temperatureTint: Color {
        guard let temp = battery.temperatureCelsius else { return .macFanMuted }
        if temp >= 40 { return .macFanCoral }
        if temp >= 35 { return .macFanAmberLight }
        return .macFanCyan
    }
    private var currentText: String { battery.currentMilliamps.map { "\(Readout.decimal(abs($0), digits: 0)) mA" } ?? "—" }
    private var voltageText: String { battery.voltageMillivolts.map { "\(Readout.decimal($0 / 1_000, digits: 2)) V" } ?? "—" }
    private var adapterText: String {
        if let watts = battery.adapterWatts { return LocalizedCopy.format("%d W rating", Int(watts.rounded())) }
        switch battery.onExternalPower {
        case true?: return LocalizedCopy.text("Connected")
        case false?: return LocalizedCopy.text("Not connected")
        case nil: return LocalizedCopy.text("Not reported")
        }
    }
    private var observedDuration: String {
        guard let first = history.first?.timestamp, let last = history.last?.timestamp else { return LocalizedCopy.text("Collecting") }
        return Readout.duration(last.timeIntervalSince(first))
    }
    private var sessionChange: String {
        guard let first = history.first?.percent, let last = history.last?.percent else { return "—" }
        return Readout.percent(text: Readout.signed(last - first))
    }
    private var sessionRate: String {
        guard let first = history.first, let last = history.last else { return LocalizedCopy.text("Stabilizing") }
        let elapsed = last.timestamp.timeIntervalSince(first.timestamp)
        guard elapsed >= 600 else { return LocalizedCopy.text("Stabilizing") }
        return Readout.percent(text: Readout.signed((last.percent - first.percent) / elapsed * 3_600)) + "/h"
    }
    private var sessionMinimumTemperature: String { history.compactMap(\.temperatureCelsius).min().map { temperatureUnit.degreesWithUnit($0) } ?? "—" }
    private var sessionMaximumTemperature: String { history.compactMap(\.temperatureCelsius).max().map { temperatureUnit.degreesWithUnit($0) } ?? "—" }
}

private struct BatteryLevelGraphic: View {
    let percent: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            GeometryReader { proxy in
                PixelBar(fraction: percent / 100, tint: tint, height: proxy.size.height - 16)
                    .padding(8)
                    .background(Color.black.opacity(0.28), in: PixelRect(14))
                    .overlay { PixelRect(14).strokeBorder(Color.macFanStroke, lineWidth: 2) }
            }
            PixelRect(3)
                .fill(Color.white.opacity(0.34))
                .frame(width: 8, height: 36)
        }
        .padding(.vertical, 7)
    }
}

private struct BatteryLevelTrail: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        Canvas(rendersAsynchronously: true) { @Sendable context, size in
            guard values.count > 1 else { return }
            let low = max(0, (values.min() ?? 0) - 1)
            let high = min(100, (values.max() ?? 100) + 1)
            let span = max(2, high - low)
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: (size.width - 2) * CGFloat(index) / CGFloat(values.count - 1),
                    y: (size.height - 2) * CGFloat(1 - (value - low) / span)
                )
            }
            context.fill(.pixelLine(points), with: .color(tint))
        }
        .accessibilityHidden(true)
    }
}

private struct BatterySessionChart: View {
    let points: [BatterySessionPoint]
    let tint: Color

    nonisolated private var minimumPercent: Double { points.map(\.percent).min() ?? 0 }
    nonisolated private var maximumPercent: Double { points.map(\.percent).max() ?? 0 }
    private var startLabel: String { points.first.map { Readout.time($0.timestamp) } ?? "—" }
    private var endLabel: String { points.last.map { Readout.time($0.timestamp) } ?? "—" }
    private var accessibilitySummary: String {
        guard let first = points.first, let last = points.last else { return LocalizedCopy.text("Collecting samples") }
        let change = last.percent - first.percent
        let chargeSummary = LocalizedCopy.format(
            "From %.0f to %.0f percent, low %.0f, high %.0f, change %+.1f percent",
            first.percent, last.percent, minimumPercent, maximumPercent, change
        )
        let duration = max(0, last.timestamp.timeIntervalSince(first.timestamp))
        let durationSummary = duration < 60
            ? LocalizedCopy.format("%d seconds observed", Int(duration.rounded()))
            : LocalizedCopy.format("%d minutes observed", Int((duration / 60).rounded()))
        let powerValues = points.compactMap(\.signedWatts)
        guard let latestPower = powerValues.last,
              let minimumPower = powerValues.min(),
              let maximumPower = powerValues.max() else {
            return LocalizedCopy.format("%@, %@, battery power unavailable", chargeSummary, durationSummary)
        }
        return LocalizedCopy.format(
            "%@, %@, latest power %@, range %@ to %@",
            chargeSummary, durationSummary, powerDescription(latestPower), powerDescription(minimumPower), powerDescription(maximumPower)
        )
    }

    private func powerDescription(_ watts: Double) -> String {
        if abs(watts) < 0.05 { return LocalizedCopy.text("0 watts") }
        return LocalizedCopy.format("%.1f watts %@", abs(watts), LocalizedCopy.text(watts > 0 ? "into the battery" : "out of the battery"))
    }

    var body: some View {
        Canvas(rendersAsynchronously: true) { @Sendable context, size in
            guard points.count > 1, let first = points.first, let last = points.last else { return }
            let elapsed = max(last.timestamp.timeIntervalSince(first.timestamp), 1)
            let low = max(0, minimumPercent - 1)
            let high = min(100, maximumPercent + 1)
            let span = max(2, high - low)
            let chargeHeight = size.height * 0.68
            let line = points.map { point in
                CGPoint(
                    x: size.width * CGFloat(point.timestamp.timeIntervalSince(first.timestamp) / elapsed),
                    y: chargeHeight * CGFloat(1 - (point.percent - low) / span)
                )
            }
            context.fill(.pixelLine(line), with: .color(tint))
            let baseline = size.height * 0.84
            var axis = Path(); axis.move(to: CGPoint(x: 0, y: baseline)); axis.addLine(to: CGPoint(x: size.width, y: baseline))
            context.stroke(axis, with: .color(.white.opacity(0.09)), lineWidth: 0.5)
            let maxPower = max(points.compactMap { $0.signedWatts.map(abs) }.max() ?? 1, 1)
            for point in points {
                guard let watts = point.signedWatts else { continue }
                let x = size.width * CGFloat(point.timestamp.timeIntervalSince(first.timestamp) / elapsed)
                let height = CGFloat(min(abs(watts) / maxPower, 1)) * size.height * 0.13
                let rect = CGRect(x: x - 1, y: watts >= 0 ? baseline - height : baseline, width: 2, height: height)
                context.fill(Path(rect), with: .color(watts >= 0 ? .macFanMint : .macFanVioletLight))
            }
        }
        .overlay(alignment: .topLeading) {
            HStack {
                Text(LocalizedCopy.text("Charge level"))
                Spacer()
                Text(Readout.percent(text: "\(Int(minimumPercent.rounded(.down)))–\(Int(maximumPercent.rounded(.up)))"))
            }
            .macFanChartTick()
            .foregroundStyle(Color.macFanMuted)
        }
        .overlay(alignment: .bottomLeading) {
            HStack {
                Text(LocalizedCopy.text("Battery flow  + in / − out"))
                Spacer()
                Text("\(startLabel)–\(endLabel)")
            }
            .macFanChartTick()
            .foregroundStyle(Color.macFanMuted)
        }
        .accessibilityLabel(LocalizedCopy.text("Visible-session battery charge and power flow chart"))
        .accessibilityValue(accessibilitySummary)
    }
}

private struct BatteryTechnicalMetric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).macFanCaption().foregroundStyle(Color.macFanMuted)
            Text(value).macFanNumber(15, weight: .medium).foregroundStyle(Color.macFanPrimary).macFanLiveNumberTransition()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
