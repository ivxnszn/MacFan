import Foundation
import SwiftUI

enum DashboardDetail: Equatable, Identifiable {
    case cpu
    case peak(Date)
    case fans
    case mode
    case insight(String)

    var id: String {
        switch self {
        case .cpu: "cpu"
        case .peak(let timestamp): "peak-\(timestamp.timeIntervalSinceReferenceDate)"
        case .fans: "fans"
        case .mode: "mode"
        case .insight(let id): "insight-\(id)"
        }
    }
}

// MARK: - Overview summary

struct OverviewStatRow: View, Equatable {
    let history: [TelemetrySample]
    let displayTemperature: SensorReading?
    let fans: [FanReading]
    let mode: FanMode
    let rangeTitle: String
    let temperatureUnit: TemperatureUnit
    let thresholdCelsius: Double
    let onSelect: (DashboardDetail) -> Void

    var body: some View {
        let temperatures = history.compactMap(\.displayTemperatureCelsius)
        let secondsAbove = InsightsEngine.secondsAbove(
            thresholdCelsius,
            history: history,
            now: history.last?.timestamp ?? .now
        )
        let currentTemperature = displayTemperature?.celsius
        let currentBand = ThermalPalette.band(for: currentTemperature)
        let delta = history.first?.displayTemperatureCelsius.flatMap { first in
            currentTemperature.map { $0 - first }
        }

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                ThermalSummaryCard(
                    temperature: currentTemperature,
                    sensorName: displayTemperature?.name,
                    band: currentBand,
                    delta: delta,
                    values: temperatures,
                    rangeTitle: rangeTitle,
                    unit: temperatureUnit,
                    action: { onSelect(.cpu) }
                )
                .frame(minWidth: 330)
                .layoutPriority(2)

                CoolingSummaryCard(
                    fans: fans,
                    mode: mode,
                    action: { onSelect(.fans) }
                )
                .frame(minWidth: 270)

                ThermalLoadCard(
                    secondsAbove: secondsAbove,
                    thresholdCelsius: thresholdCelsius,
                    rangeTitle: rangeTitle,
                    unit: temperatureUnit,
                    action: { onSelect(.cpu) }
                )
                .frame(minWidth: 230)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 860)

            VStack(spacing: 12) {
                ThermalSummaryCard(
                    temperature: currentTemperature,
                    sensorName: displayTemperature?.name,
                    band: currentBand,
                    delta: delta,
                    values: temperatures,
                    rangeTitle: rangeTitle,
                    unit: temperatureUnit,
                    action: { onSelect(.cpu) }
                )
                HStack(spacing: 12) {
                    CoolingSummaryCard(fans: fans, mode: mode, action: { onSelect(.fans) })
                    ThermalLoadCard(
                        secondsAbove: secondsAbove,
                        thresholdCelsius: thresholdCelsius,
                        rangeTitle: rangeTitle,
                        unit: temperatureUnit,
                        action: { onSelect(.cpu) }
                    )
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static func == (lhs: OverviewStatRow, rhs: OverviewStatRow) -> Bool {
        lhs.history == rhs.history &&
        lhs.displayTemperature == rhs.displayTemperature &&
        lhs.fans == rhs.fans &&
        lhs.mode == rhs.mode &&
        lhs.rangeTitle == rhs.rangeTitle &&
        lhs.temperatureUnit == rhs.temperatureUnit &&
        lhs.thresholdCelsius == rhs.thresholdCelsius
    }
}

private struct ThermalSummaryCard: View {
    let temperature: Double?
    let sensorName: String?
    let band: ThermalBand
    let delta: Double?
    let values: [Double]
    let rangeTitle: String
    let unit: TemperatureUnit
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .bottom, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    Label(LocalizedCopy.text("CPU temperature"), systemImage: "thermometer.medium")
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanSecondary)
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(temperature.map { "\(Int(unit.convert($0).rounded()))°" } ?? "—")
                            .macFanDisplayNumber(42)
                            .foregroundStyle(Color.macFanPrimary)
                            .macFanLiveNumberTransition()
                        Text(band.label)
                            .macFanSubhead()
                            .foregroundStyle(band.color)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(band.color.opacity(0.11), in: PixelRect(4))
                    }
                    HStack(spacing: 6) {
                        Text(sensorName ?? LocalizedCopy.text("Waiting for sensor")).macFanCallout()
                        if let delta, abs(delta) >= 0.5 {
                            let displayDelta = unit == .celsius ? delta : delta * 9 / 5
                            Text(LocalizedCopy.format("%@%d° in %@", displayDelta > 0 ? "+" : "", Int(displayDelta.rounded()), rangeTitle))
                                .macFanChartTick()
                                .foregroundStyle(delta > 0 ? Color.macFanAmberLight : Color.macFanSky)
                        }
                    }
                    .foregroundStyle(Color.macFanSecondary)
                }
                Spacer(minLength: 8)
                if values.count > 1 {
                    Sparkline(values: Array(values.suffix(60)), color: band.color, minimumSpan: 5)
                        .frame(minWidth: 150, idealWidth: 220, maxWidth: 260, minHeight: 52, maxHeight: 52)
                } else {
                    Text(LocalizedCopy.text("Collecting trend"))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanMuted)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: .infinity, alignment: .topLeading)
            .macFanCard(padding: MacFanMetrics.cardPadding, radius: MacFanMetrics.radiusL)
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .macFanHoverSpecial()
        .help(LocalizedCopy.text("Inspect CPU temperature details"))
        .accessibilityIdentifier("overview-cpu-detail")
    }
}

private struct CoolingSummaryCard: View {
    let fans: [FanReading]
    let mode: FanMode
    let action: () -> Void

    private var averageRPM: Double? {
        fans.isEmpty ? nil : fans.map(\.actualRPM).reduce(0, +) / Double(fans.count)
    }

    private var effort: Double {
        fans.isEmpty ? 0 : fans.map(\.normalizedActual).reduce(0, +) / Double(fans.count)
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label(LocalizedCopy.text("Cooling"), systemImage: "fanblades.fill")
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanSecondary)
                    Spacer()
                    Text(mode.uiTitle)
                        .macFanSubhead()
                        .foregroundStyle(mode.uiAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(mode.uiAccent.opacity(0.11), in: PixelRect(4))
                }
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    Text(fans.isEmpty ? "—" : (averageRPM ?? 0) < 1 ? LocalizedCopy.text("Idle") : Readout.decimal(averageRPM ?? 0, digits: 0))
                        .macFanDisplayNumber((averageRPM ?? 0) < 1 ? 30 : 34)
                        .foregroundStyle(Color.macFanPrimary)
                        .macFanLiveNumberTransition()
                    if (averageRPM ?? 0) >= 1 {
                        Text(LocalizedCopy.text("RPM")).macFanCallout().foregroundStyle(Color.macFanSecondary)
                    }
                }
                .animation(.easeOut(duration: 0.22), value: averageRPM ?? 0)
                PixelBar(fraction: effort, tint: .macFanViolet)
                HStack(spacing: 10) {
                    Text(fans.isEmpty ? LocalizedCopy.text("This Mac reports no fan.") : LocalizedCopy.format("%d%% effort · %d fans", Int((effort * 100).rounded()), fans.count))
                        .macFanBody()
                        .foregroundStyle(Color.macFanPrimary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: .infinity, alignment: .topLeading)
            .macFanCard(padding: MacFanMetrics.cardPadding, radius: MacFanMetrics.radiusL)
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .macFanHoverSpecial()
        .help(LocalizedCopy.text("Inspect fan and control details"))
        .accessibilityIdentifier("overview-fans-detail")
    }
}

/// How long the CPU stayed above the Smart threshold in the selected range.
private struct ThermalLoadCard: View {
    let secondsAbove: TimeInterval
    let thresholdCelsius: Double
    let rangeTitle: String
    let unit: TemperatureUnit
    let action: () -> Void

    private var isHot: Bool { secondsAbove >= 1 }
    private var tint: Color { isHot ? .macFanAmber : .macFanMint }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(LocalizedCopy.text("Thermal load"), systemImage: isHot ? "flame.fill" : "checkmark.seal.fill")
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanSecondary)
                    Spacer()
                    Text(rangeTitle).macFanCallout().foregroundStyle(Color.macFanMuted)
                }
                Text(isHot ? Readout.duration(secondsAbove) : "0 min")
                    .macFanDisplayNumber(34)
                    .foregroundStyle(tint)
                    .macFanLiveNumberTransition()
                Text(LocalizedCopy.format("above the Smart threshold, %@", unit.degreesWithUnit(thresholdCelsius)))
                    .macFanBody()
                    .foregroundStyle(Color.macFanPrimary)

                HStack {
                    Text(LocalizedCopy.text("Inspect heat curve")).macFanSubhead()
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color.macFanVioletLight)
            }
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: .infinity, alignment: .topLeading)
            .macFanCard(padding: MacFanMetrics.cardPadding, radius: MacFanMetrics.radiusL)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.22), value: secondsAbove)
        }
        .buttonStyle(MacFanPressableStyle())
        .macFanHoverSpecial()
        .help(LocalizedCopy.text("Time held above the Smart Boost threshold"))
        .accessibilityIdentifier("overview-thermal-load")
    }
}

// MARK: - Range-aware overview insights

struct InlineOverviewInsights: View {
    let history: [TelemetrySample]
    let thresholdCelsius: Double
    let hardwareMaximumRPM: Double
    let temperatureUnit: TemperatureUnit
    let onSelect: (TelemetrySample) -> Void

    private var peak: TelemetrySample? {
        history.max { ($0.displayMaximumTemperatureCelsius ?? -.infinity) < ($1.displayMaximumTemperatureCelsius ?? -.infinity) }
    }

    private var firstHotSample: TelemetrySample? {
        history.first { ($0.displayTemperatureCelsius ?? -.infinity) >= thresholdCelsius }
    }

    private var fanResponse: FanResponseMatch? {
        InsightsEngine.fanResponseMatch(
            history: history,
            hardwareMaximumRPM: hardwareMaximumRPM,
            thresholdCelsius: thresholdCelsius
        )
    }

    var body: some View {
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(LocalizedCopy.text("What changed"), systemImage: "sparkles")
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanPrimary)
                    Spacer()
                    Text(LocalizedCopy.text("Selected range"))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanMuted)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { insightChips }
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) { insightChips }
                }
            }
        }
    }

    @ViewBuilder
    private var insightChips: some View {
        if let peak, let temperature = peak.displayMaximumTemperatureCelsius {
            OverviewInsightChip(
                icon: "thermometer.high",
                title: LocalizedCopy.format("Peak %@", temperatureUnit.degreesWithUnit(temperature)),
                detail: Readout.time(peak.timestamp),
                tint: ThermalPalette.band(for: temperature).color
            ) { onSelect(peak) }
        }

        let seconds = InsightsEngine.secondsAbove(
            thresholdCelsius,
            history: history,
            now: history.last?.timestamp ?? .now
        )
        OverviewInsightChip(
            icon: seconds > 0 ? "flame.fill" : "checkmark.seal.fill",
            title: seconds > 0 ? LocalizedCopy.format("Above Smart for %@", Readout.duration(seconds)) : LocalizedCopy.text("Below Smart threshold"),
            detail: LocalizedCopy.format("Threshold %@", temperatureUnit.degreesWithUnit(thresholdCelsius)),
            tint: seconds > 0 ? .macFanAmber : .macFanMint
        ) {
            if let firstHotSample { onSelect(firstHotSample) }
        }

        if let fanResponse {
            OverviewInsightChip(
                icon: "fanblades.fill",
                title: LocalizedCopy.format("Fan response %@", Readout.duration(fanResponse.seconds)),
                detail: LocalizedCopy.text("Reached 90% of maximum"),
                tint: .macFanVioletLight
            ) { onSelect(fanResponse.response) }
        } else if firstHotSample != nil {
            OverviewInsightChip(
                icon: "waveform.path.ecg",
                title: LocalizedCopy.text("No near-maximum response observed"),
                detail: LocalizedCopy.text("The elevated episode may have been brief"),
                tint: .macFanBlue
            ) { if let sample = history.last { onSelect(sample) } }
        } else {
            OverviewInsightChip(
                icon: "checkmark.seal.fill",
                title: LocalizedCopy.text("No elevated episode"),
                detail: LocalizedCopy.text("CPU stayed below the Smart threshold"),
                tint: .macFanMint
            ) { if let sample = history.last { onSelect(sample) } }
        }
    }
}

private struct OverviewInsightChip: View {
    let icon: String
    let title: String
    let detail: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .macFanSubhead()
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.12), in: PixelRect(9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).macFanSubhead().foregroundStyle(Color.macFanPrimary)
                    Text(detail).macFanCallout().foregroundStyle(Color.macFanSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .macFanChartTick()
                    .foregroundStyle(Color.macFanMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity)
            .background(Color.white.opacity(0.035), in: PixelRect(MacFanMetrics.radius))
            .overlay { PixelRect(MacFanMetrics.radius).strokeBorder(Color.white.opacity(0.065), lineWidth: 1) }
        }
        .buttonStyle(MacFanPressableStyle())
        .help(LocalizedCopy.text("Show this point on the chart"))
    }
}

struct SupportingAnalyticsRow: View, Equatable {
    let history: [TelemetrySample]
    let range: HistoryRange

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(LocalizedCopy.text("Supporting analytics"))
                .macFanHeadline()
                .foregroundStyle(Color.macFanPrimary)

            HStack(spacing: MacFanMetrics.spacing) {
                AnalyticsCard(title: LocalizedCopy.text("Thermal bands"), content: {
                    BandDistributionView(history: history, range: range)
                })

                AnalyticsCard(title: LocalizedCopy.text("Control modes"), content: {
                    ModeBreakdownView(history: history, range: range)
                })

                AnalyticsCard(title: LocalizedCopy.text("Recorded coverage"), content: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedCopy.format("%d%% of selected range", Int((recordedCoverage * 100).rounded())))
                            .macFanNumber(13, weight: .semibold)
                            .foregroundStyle(Color.macFanPrimary)
                        Text(LocalizedCopy.format("%d recorded plot intervals", max(history.count - 1, 0)))
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                    }
                })
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, MacFanMetrics.spacingS)
    }

    private var recordedCoverage: Double {
        guard range.interval > 0 else { return 0 }
        return min(recordedHistoryDuration(history, range: range) / range.interval, 1)
    }
}

private struct AnalyticsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .macFanLabel(tracking: 0.3)
                .foregroundStyle(Color.macFanMuted)
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .macFanCard(padding: 14, radius: 12)
    }
}

private struct BandDistributionView: View {
    let history: [TelemetrySample]
    let range: HistoryRange

    var body: some View {
        let durations = recordedHistoryDurations(
            history,
            range: range,
            exact: \TelemetrySample.thermalBandDurations
        ) { sample in
            sample.displayTemperatureCelsius.map { ThermalPalette.band(for: $0) }
        }
        let total = durations.values.reduce(0, +)
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { proxy in
                HStack(spacing: 1) {
                    ForEach([ThermalBand.cool, .indigo, .violet, .amber, .hot], id: \.self) { band in
                        let fraction = total > 0 ? (durations[band] ?? 0) / total : 0
                        if fraction > 0 {
                            Rectangle()
                                .fill(band.color.opacity(0.85))
                                .frame(width: max(1, proxy.size.width * fraction))
                        }
                    }
                }
                .clipShape(PixelRect(4))
            }
            .frame(height: 6)
            HStack(spacing: 8) {
                ForEach([ThermalBand.cool, .indigo, .violet, .amber, .hot], id: \.self) { band in
                    let fraction = total > 0 ? (durations[band] ?? 0) / total : 0
                    if fraction >= 0.01 {
                        HStack(spacing: 4) {
                            band.color.frame(width: 6, height: 6)
                            Text("\(band.label) \(Readout.percent(fraction * 100))")
                                .macFanChartTick()
                                .foregroundStyle(Color.macFanSecondary)
                        }
                    }
                }
            }
        }
    }

}

private struct ModeBreakdownView: View {
    let history: [TelemetrySample]
    let range: HistoryRange

    var body: some View {
        let durations = recordedHistoryDurations(
            history,
            range: range,
            exact: \TelemetrySample.modeDurations
        ) { Optional($0.mode) }
        let total = durations.values.reduce(0, +)
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { proxy in
                HStack(spacing: 1) {
                    ForEach([FanMode.system, .smartBoost, .max, .expert], id: \.self) { mode in
                        let fraction = total > 0 ? (durations[mode] ?? 0) / total : 0
                        if fraction > 0 {
                            Rectangle()
                                .fill(mode.uiAccent.opacity(0.82))
                                .frame(width: max(1, proxy.size.width * fraction))
                        }
                    }
                }
                .clipShape(PixelRect(4))
            }
            .frame(height: 6)
            HStack(spacing: 10) {
                ForEach([FanMode.system, .smartBoost, .max, .expert], id: \.self) { mode in
                    let fraction = total > 0 ? (durations[mode] ?? 0) / total : 0
                    if fraction >= 0.01 {
                        Text("\(mode.uiTitle) \(Readout.percent(fraction * 100))")
                            .macFanChartTick()
                            .foregroundStyle(Color.macFanSecondary)
                    }
                }
            }
        }
    }

}

private func recordedHistoryDuration(_ history: [TelemetrySample], range: HistoryRange) -> TimeInterval {
    guard !history.isEmpty else { return 0 }
    var result: TimeInterval = 0
    for (index, sample) in history.enumerated() {
        if let exact = sample.recordedCoverageSeconds {
            result += max(0, exact)
        } else if index + 1 < history.count {
            let inferred = history[index + 1].timestamp.timeIntervalSince(sample.timestamp)
            if inferred > 0, inferred <= range.gapThreshold { result += inferred }
        }
    }
    return result
}

private func recordedHistoryDurations<Key: Hashable>(
    _ history: [TelemetrySample],
    range: HistoryRange,
    exact: KeyPath<TelemetrySample, [Key: TimeInterval]?>,
    key: (TelemetrySample) -> Key?
) -> [Key: TimeInterval] {
    guard !history.isEmpty else { return [:] }
    var result: [Key: TimeInterval] = [:]
    for (index, sample) in history.enumerated() {
        if let exactDurations = sample[keyPath: exact] {
            for (bucket, duration) in exactDurations where duration > 0 {
                result[bucket, default: 0] += duration
            }
            continue
        }
        guard index + 1 < history.count, let bucket = key(sample) else { continue }
        let inferred = history[index + 1].timestamp.timeIntervalSince(sample.timestamp)
        guard inferred > 0, inferred <= range.gapThreshold else { continue }
        result[bucket, default: 0] += inferred
    }
    return result
}

// MARK: - Hardware strip

/// Which Mac this is, on one line.
struct OverviewContextStrip: View, Equatable {
    let snapshot: ThermalSnapshot
    let usage: SystemUsage?

    private var specs: MacSpecs { fetchMacSpecs() }

    private var dotColor: Color {
        switch ThermalStatusCopy.healthDot(thermalStateRaw: usage?.thermalStateRaw) {
        case .unknown: .macFanMuted
        case .nominal: .macFanMint
        case .fair: .macFanAmberLight
        case .serious: .macFanCoral
        }
    }

    private var session: String {
        let hardware = LocalizedCopy.format("%d sensors · %d fans", snapshot.sensors.count, snapshot.fans.count)
        guard let uptime = usage?.uptime, uptime > 3_600 else { return hardware }
        return "\(hardware) · \(Readout.duration(uptime))"
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            strip(showsSession: true)
            strip(showsSession: false)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private func strip(showsSession: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "laptopcomputer")
                .macFanCallout()
                .foregroundStyle(Color.macFanVioletLight)
            Text(specs.name)
                .macFanSubhead()
                .foregroundStyle(Color.macFanPrimary)
            Text(specs.summary)
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
            Spacer(minLength: 8)
            if showsSession {
                dotColor.frame(width: 6, height: 6)
                Text(session)
                    .macFanCallout()
                    .foregroundStyle(Color.macFanMuted)
            }
        }
        .lineLimit(1)
    }

    static func == (lhs: OverviewContextStrip, rhs: OverviewContextStrip) -> Bool {
        lhs.snapshot.sourceStatus == rhs.snapshot.sourceStatus &&
        lhs.snapshot.sensors.count == rhs.snapshot.sensors.count &&
        lhs.snapshot.fans.count == rhs.snapshot.fans.count &&
        lhs.usage?.thermalStateRaw == rhs.usage?.thermalStateRaw &&
        lhs.usage.map { Readout.duration($0.uptime) } == rhs.usage.map { Readout.duration($0.uptime) }
    }
}
