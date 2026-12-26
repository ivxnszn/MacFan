import SwiftUI

/// The evidence behind a card or a finding, in the column on the right.
struct DashboardInspector: View {
    let detail: DashboardDetail
    let insight: Insight?
    let evidenceSample: TelemetrySample?
    let onRevealInChart: (TelemetrySample) -> Void
    let onClose: () -> Void
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings

    private var history: [TelemetrySample] { thermal.history }
    private var snapshot: ThermalSnapshot { thermal.snapshot }
    private var mode: FanMode { control.activeMode }
    private var range: HistoryRange { thermal.selectedRange }
    private var temperatureUnit: TemperatureUnit { settings.temperatureUnit }

    private var peakSample: TelemetrySample? {
        history.max {
            ($0.displayMaximumTemperatureCelsius ?? -.infinity) < ($1.displayMaximumTemperatureCelsius ?? -.infinity)
        }
    }

    private var detailSample: TelemetrySample? {
        switch detail {
        case .peak(let timestamp):
            history.min {
                abs($0.timestamp.timeIntervalSince(timestamp)) < abs($1.timestamp.timeIntervalSince(timestamp))
            }
        case .insight:
            evidenceSample
        default:
            nil
        }
    }

    private var temperatures: [Double] { history.compactMap(\.displayTemperatureCelsius) }
    private var minimumTemperature: Double? { history.compactMap(\.displayMinimumTemperatureCelsius).min() }
    private var maximumTemperature: Double? { history.compactMap(\.displayMaximumTemperatureCelsius).max() }
    private var averageTemperature: Double? {
        let values = history.compactMap { sample -> (Double, Double)? in
            guard let value = sample.displayTemperatureCelsius else { return nil }
            return (value, max(sample.recordedCoverageSeconds ?? 1, 0.001))
        }
        let weight = values.reduce(0) { $0 + $1.1 }
        guard weight > 0 else { return nil }
        return values.reduce(0) { $0 + $1.0 * $1.1 } / weight
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                inspectorHeader
                switch detail {
                case .cpu:
                    temperatureDetail
                case .peak:
                    sampleEvidence(detailSample ?? peakSample)
                case .fans:
                    fanDetail
                case .mode:
                    modeDetail
                case .insight:
                    insightDetail
                }
            }
            .padding(18)
        }
        .background(Color.macFanCanvas)
        .onExitCommand(perform: onClose)
    }

    private var inspectorHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: headerIcon)
                .macFanHeadline()
                .foregroundStyle(headerTint)
                .frame(width: 34, height: 34)
                .background(headerTint.opacity(0.12), in: PixelRect(10))
            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle).macFanTitle2().foregroundStyle(Color.macFanPrimary)
                Text(headerSubtitle).macFanCallout().foregroundStyle(Color.macFanSecondary)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .macFanCaption()
                    .foregroundStyle(Color.macFanSecondary)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.05), in: PixelRect(8))
            }
            .buttonStyle(MacFanPressableStyle(pressedScale: 0.97))
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(LocalizedCopy.text("Close details"))
        }
    }

    @ViewBuilder private var temperatureDetail: some View {
        VStack(alignment: .leading, spacing: 12) {
            InspectorSectionTitle(LocalizedCopy.text("Recorded range"), detail: range.title)
            HStack(spacing: 8) {
                InspectorMetric(label: LocalizedCopy.text("Minimum"), value: minimumTemperature.map(temperatureUnit.degreesWithUnit) ?? "—", tint: .macFanSky)
                InspectorMetric(label: LocalizedCopy.text("Average"), value: averageTemperature.map(temperatureUnit.degreesWithUnit) ?? "—", tint: .macFanVioletLight)
                InspectorMetric(label: LocalizedCopy.text("Maximum"), value: maximumTemperature.map(temperatureUnit.degreesWithUnit) ?? "—", tint: maximumTemperature.map { ThermalPalette.band(for: $0).color } ?? .macFanMuted)
            }
            if temperatures.count > 1 {
                Sparkline(values: temperatures, color: ThermalPalette.band(for: temperatures.last).color, minimumSpan: 5)
                    .frame(height: 62)
                    .padding(12)
                    .background(Color.white.opacity(0.025), in: PixelRect(12))
            }
            Text(LocalizedCopy.text("The line uses CPU temperature. Long-range minimum and maximum preserve brief CPU excursions inside each rollup bucket."))
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
        }
        .macFanCard(padding: 14, radius: 14)

        if let peakSample { revealButton(sample: peakSample, title: LocalizedCopy.text("Reveal highest point")) }
    }

    @ViewBuilder private func sampleEvidence(_ sample: TelemetrySample?) -> some View {
        if let sample {
            let temperature = sample.displayMaximumTemperatureCelsius
            VStack(alignment: .leading, spacing: 12) {
                InspectorSectionTitle(LocalizedCopy.text("Observed evidence"), detail: Readout.time(sample.timestamp, showsDay: true))
                InspectorEvidenceRow(label: LocalizedCopy.text("CPU peak"), value: temperature.map(temperatureUnit.degreesWithUnit) ?? LocalizedCopy.text("Unavailable"), tint: temperature.map { ThermalPalette.band(for: $0).color } ?? .macFanMuted)
                InspectorEvidenceRow(label: LocalizedCopy.text("Average fan speed"), value: sample.averageActualRPM.map { Readout.rpm($0) } ?? LocalizedCopy.text("Unavailable"), tint: .macFanVioletLight)
                InspectorEvidenceRow(label: LocalizedCopy.text("Cooling mode"), value: sample.mode.uiTitle, tint: sample.mode.uiAccent)
                InspectorEvidenceRow(label: LocalizedCopy.text("Control state"), value: sample.capability.title, tint: sample.capability.canControl ? .macFanMint : .macFanAmberLight)
            }
            .macFanCard(padding: 14, radius: 14)
            revealButton(sample: sample, title: LocalizedCopy.text("Reveal on thermal chart"))
        } else {
            Text(LocalizedCopy.text("This observation is no longer inside the selected history range."))
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
                .macFanCard(padding: 14, radius: 14)
        }
    }

    private var fanDetail: some View {
        VStack(alignment: .leading, spacing: 12) {
            InspectorSectionTitle(LocalizedCopy.text("Live fan bank"), detail: mode.uiTitle)
            if snapshot.fans.isEmpty {
                Text(LocalizedCopy.text("Waiting for fan telemetry")).macFanCallout().foregroundStyle(Color.macFanSecondary)
            } else {
                ForEach(snapshot.fans) { fan in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(fan.name).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                            Spacer()
                            Text(fan.actualRPM < 1 ? (mode == .max ? LocalizedCopy.text("Targeting max") : LocalizedCopy.text("Stopped")) : Readout.rpm(fan.actualRPM))
                                .macFanNumber(14, weight: .semibold)
                                .foregroundStyle(Color.macFanPrimary)
                        }
                        PixelBar(fraction: fan.normalizedActual, tint: .macFanVioletLight)
                        Text(LocalizedCopy.format("Reported range %d–%d RPM · SMC target %@", Int(fan.minimumRPM), Int(fan.maximumRPM), fan.firmwareTargetRPM == nil ? LocalizedCopy.text("Auto") : fan.displayFirmwareTarget))
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                    }
                    if fan.id != snapshot.fans.last?.id { Divider().overlay(Color.white.opacity(0.06)) }
                }
            }
            Text(LocalizedCopy.text("MacFan reports requested and actual RPM separately. Electrical fan wattage is not exposed reliably by Apple SMC."))
                .macFanCallout()
                .foregroundStyle(Color.macFanMuted)
        }
        .macFanCard(padding: 14, radius: 14)
    }

    private var modeDetail: some View {
        VStack(alignment: .leading, spacing: 12) {
            InspectorSectionTitle(LocalizedCopy.text("Current cooling behavior"), detail: mode.uiTitle)
            InspectorEvidenceRow(label: LocalizedCopy.text("Mode"), value: mode.uiTitle, tint: mode.uiAccent)
            InspectorEvidenceRow(label: LocalizedCopy.text("Behavior"), value: mode.uiSubtitle, tint: Color.macFanSecondary)
            InspectorEvidenceRow(label: LocalizedCopy.text("Watchdog"), value: mode == .system ? LocalizedCopy.text("macOS owns the fans") : LocalizedCopy.text("Restores Auto if MacFan exits"), tint: .macFanMint)
            Text(LocalizedCopy.text("The helper only accepts validated fan targets and returns control to macOS if MacFan stops responding."))
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
        }
        .macFanCard(padding: 14, radius: 14)
    }

    @ViewBuilder private var insightDetail: some View {
        if let insight {
            VStack(alignment: .leading, spacing: 10) {
                InspectorSectionTitle(LocalizedCopy.text("Why this appears"), detail: LocalizedCopy.text("Recorded evidence"))
                Text(insight.detail).macFanBody().foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.text("MacFan does not extrapolate across sleep or missing telemetry. Coverage and duration summaries use only observed intervals."))
                    .macFanCallout()
                    .foregroundStyle(Color.macFanSecondary)
            }
            .macFanCard(padding: 14, radius: 14)
        }
        sampleEvidence(detailSample)
    }

    private func revealButton(sample: TelemetrySample, title: String) -> some View {
        Button { onRevealInChart(sample) } label: {
            HStack {
                Text(title).macFanHeadline()
                Spacer()
                Image(systemName: "arrow.up.right")
            }
            .foregroundStyle(Color.macFanPrimary)
            .padding(.horizontal, 13)
            .frame(height: 42)
            .background(Color.macFanViolet.opacity(0.15), in: PixelRect(11))
            .overlay { PixelRect(11).strokeBorder(Color.macFanViolet.opacity(0.32), lineWidth: 1) }
        }
        .buttonStyle(MacFanPressableStyle())
    }

    private var headerTitle: String {
        switch detail {
        case .cpu: LocalizedCopy.text("CPU temperature")
        case .peak: LocalizedCopy.text("Highest recorded")
        case .fans: LocalizedCopy.text("Cooling response")
        case .mode: LocalizedCopy.text("Control mode")
        case .insight: insight?.title ?? LocalizedCopy.text("Finding")
        }
    }

    private var headerSubtitle: String {
        switch detail {
        case .cpu: LocalizedCopy.text("Range statistics and preserved extrema")
        case .peak: LocalizedCopy.text("The sample behind the headline")
        case .fans: LocalizedCopy.text("Actual speed, limits, and SMC target")
        case .mode: LocalizedCopy.text("Behavior and fail-safe ownership")
        case .insight: LocalizedCopy.text("Evidence, not an estimate")
        }
    }

    private var headerIcon: String {
        switch detail {
        case .cpu: "thermometer.medium"
        case .peak: "chart.line.uptrend.xyaxis"
        case .fans: "fanblades.fill"
        case .mode: "fanblades"
        case .insight: insight?.icon ?? "sparkles"
        }
    }

    private var headerTint: Color {
        switch detail {
        case .cpu: return ThermalPalette.band(for: snapshot.displayTemperature?.celsius).color
        case .peak: return ThermalPalette.band(for: detailSample?.displayMaximumTemperatureCelsius).color
        case .fans: return Color.macFanVioletLight
        case .mode: return mode.uiAccent
        case .insight:
            guard let insight else { return .macFanVioletLight }
            switch insight.severity {
            case .info: return Color.macFanBlue
            case .notice: return Color.macFanAmber
            case .warning: return Color.macFanCoral
            }
        }
    }
}

private struct InspectorSectionTitle: View {
    let title: String
    let detail: String

    init(_ title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                Spacer(minLength: 8)
                Text(detail).macFanCallout().foregroundStyle(Color.macFanMuted)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                Text(detail).macFanCallout().foregroundStyle(Color.macFanMuted)
            }
        }
    }
}

private struct InspectorMetric: View {
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).macFanSectionLabel()
            Text(value).macFanNumber(15, weight: .semibold).foregroundStyle(tint).macFanLiveNumberTransition()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(0.025), in: PixelRect(10))
        .animation(.easeOut(duration: 0.18), value: value)
    }
}

private struct InspectorEvidenceRow: View {
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).macFanCallout().foregroundStyle(Color.macFanSecondary)
            Spacer(minLength: 10)
            Text(value)
                .font(.macFanNumeric(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .macFanLiveNumberTransition()
        }
        .animation(.easeOut(duration: 0.18), value: value)
    }
}
