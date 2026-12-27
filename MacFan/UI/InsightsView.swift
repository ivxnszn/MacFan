import SwiftUI

/// What the last 24 recorded hours say: a recap, then the findings with the
/// sample that supports each one.
struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @State private var insights: [Insight] = []
    @State private var history: [TelemetrySample] = []
    @State private var isLoading = true
    private let sampler = SystemUsageScheduler.shared
    let onSelect: (Insight, TelemetrySample?) -> Void

    init(onSelect: @escaping (Insight, TelemetrySample?) -> Void = { _, _ in }) {
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ThermalBriefCard(
                currentTemperature: thermal.snapshot.displayTemperature?.celsius,
                history: history,
                unit: settings.temperatureUnit,
                hardwareMaximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max()
            )

            if isLoading && insights.isEmpty {
                ProgressView(LocalizedCopy.text("Reading recorded evidence…"))
                    .controlSize(.small)
                    .macFanCallout()
                    .foregroundStyle(Color.macFanSecondary)
                    .frame(maxWidth: .infinity, minHeight: 150)
                    .macFanCard(padding: 18, radius: 16)
            } else if insights.isEmpty {
                ContentUnavailableView(
                    LocalizedCopy.text("More history needed"),
                    systemImage: "waveform.path.ecg",
                    description: Text(LocalizedCopy.text("Keep MacFan running locally and this brief will fill with observed peaks, cooling response, and control time."))
                )
                .frame(maxWidth: .infinity, minHeight: 190)
                .macFanCard(padding: 18, radius: 16)
            } else {
                ForEach(groups, id: \.title) { group in
                    InsightSection(
                        title: group.title,
                        subtitle: group.subtitle,
                        insights: group.items,
                        evidence: evidence(for:),
                        onSelect: onSelect
                    )
                }
            }

            Label(LocalizedCopy.text("Computed locally from recorded telemetry — no cloud or analytics"), systemImage: "lock.shield")
                .macFanCallout()
                .foregroundStyle(Color.macFanMuted)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
        }
        .task(id: thermal.isDashboardVisible) {
            guard thermal.isDashboardVisible else { return }
            await refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                await refresh()
            }
        }
    }

    private var groups: [(title: String, subtitle: String, items: [Insight])] {
        let thermalIDs: Set<String> = ["peak", "time-above", "fan-response"]
        let nowIDs: Set<String> = ["throttling", "swap"]
        let activityIDs: Set<String> = ["control-time", "uptime"]
        return [
            (LocalizedCopy.text("Right now"), LocalizedCopy.text("Live macOS context"), insights.filter { nowIDs.contains($0.id) }),
            (LocalizedCopy.text("Thermal record"), LocalizedCopy.text("Peaks, exposure, and cooling response"), insights.filter { thermalIDs.contains($0.id) }),
            (LocalizedCopy.text("Activity"), LocalizedCopy.text("MacFan control and host context"), insights.filter { activityIDs.contains($0.id) })
        ].filter { !$0.items.isEmpty }
    }

    private func evidence(for insight: Insight) -> TelemetrySample? {
        switch insight.id {
        case "peak":
            history.max {
                ($0.displayMaximumTemperatureCelsius ?? -.infinity) < ($1.displayMaximumTemperatureCelsius ?? -.infinity)
            }
        case "time-above":
            history.first { ($0.displayMaximumTemperatureCelsius ?? -.infinity) >= ThermalPalette.amberMinimum }
                ?? history.last
        case "fan-response":
            InsightsEngine.fanResponseMatch(
                history: history,
                hardwareMaximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max() ?? 0
            )?.response ?? history.first {
                ($0.displayMaximumTemperatureCelsius ?? -.infinity) >= InsightsEngine.hotThresholdCelsius
            }
        case "control-time":
            history.first { $0.mode != .system }
        default:
            history.last
        }
    }

    private func refresh() async {
        let nextHistory = await model.dailyHistory()
        let usage = await sampler.sample()
        guard !Task.isCancelled else { return }
        let nextInsights = InsightsEngine.insights(
            history: nextHistory,
            now: .now,
            uptime: usage.uptime,
            thermalStateRaw: usage.thermalStateRaw,
            swapUsedBytes: usage.swapUsedBytes,
            hardwareMaximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max(),
            unit: settings.temperatureUnit
        )
        if nextHistory != history { history = nextHistory }
        if nextInsights != insights { insights = nextInsights }
        isLoading = false
    }
}

private struct ThermalBriefCard: View {
    let currentTemperature: Double?
    let history: [TelemetrySample]
    let unit: TemperatureUnit
    let hardwareMaximumRPM: Double?

    private var peak: Double? { history.compactMap(\.displayMaximumTemperatureCelsius).max() }
    private var currentBand: ThermalBand { ThermalPalette.band(for: currentTemperature) }
    private var coverage: TimeInterval {
        history.enumerated().reduce(0) { total, entry in
            let index = entry.offset
            let sample = entry.element
            if let exact = sample.recordedCoverageSeconds { return total + max(0, exact) }
            guard index + 1 < history.count else { return total }
            return total + min(max(history[index + 1].timestamp.timeIntervalSince(sample.timestamp), 0), 30)
        }
    }
    private var coverageFraction: Double {
        let window: TimeInterval = 24 * 3600
        return min(1.0, max(0, coverage / window))
    }
    private var avgTemp: Double? { InsightsEngine.averageTemperature(history: history) }
    private var bandFracs: [ThermalBand: Double] { InsightsEngine.bandDistribution(history: history) }
    private var recentValues: [Double] {
        Array(history.suffix(32).compactMap(\.displayTemperatureCelsius))
    }
    private var recentFanEffort: [Double] {
        Array(history.suffix(24).compactMap { s in
            guard let rpm = s.averageActualRPM, let maxR = hardwareMaximumRPM, maxR > 5 else { return nil }
            return min(1.0, max(0.0, rpm / maxR))
        })
    }
    private var hotSeconds: TimeInterval {
        InsightsEngine.secondsAbove(InsightsEngine.hotThresholdCelsius, history: history, now: .now)
    }
    private var swing: Double? { InsightsEngine.temperatureSwing(history: history) }
    private var hotEpisodes: Int { InsightsEngine.hotEpisodeCount(history: history) }
    private var coolShare: Double? { InsightsEngine.coolShare(history: history) }

    private var advice: (icon: String, text: String, tint: Color)? {
        switch InsightsEngine.recapAdvice(history: history, hardwareMaximumRPM: hardwareMaximumRPM, now: .now) {
        case .slowFans(let delay):
            ("fanblades", LocalizedCopy.format("The fans needed %@ to follow the heat. Smart starts them earlier.", Readout.duration(delay)), .macFanAmber)
        case .longHeat(let seconds):
            ("flame", LocalizedCopy.format("%@ above %@ in 24 hours. Smart starts the fans earlier under long loads.", Readout.duration(seconds), unit.degreesWithUnit(InsightsEngine.hotThresholdCelsius)), .macFanAmber)
        case .mostlyCool(let share):
            ("leaf", LocalizedCopy.format("%d%% of the recorded time under %@.", Int((share * 100).rounded()), unit.degreesWithUnit(ThermalPalette.violetMinimum)), .macFanMint)
        case nil:
            nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: MacFanMetrics.spacingS) {
                Label(LocalizedCopy.text("Thermal recap"), systemImage: "sparkles")
                    .accessibilityIdentifier("history-recap-title")
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanPrimary)
                Spacer()
                Text(LocalizedCopy.text("Last 24 hours")).macFanCallout().foregroundStyle(Color.macFanMuted)
            }

            EvenGrid(minimum: 130, spacing: 14) {
                RecapMetric(
                    label: LocalizedCopy.text("Now"),
                    value: currentTemperature.map(unit.degrees) ?? "—",
                    tint: currentBand.color,
                    note: currentTemperature == nil ? nil : currentBand.label
                )
                RecapMetric(
                    label: LocalizedCopy.text("Peak"),
                    value: peak.map(unit.degrees) ?? "—",
                    tint: ThermalPalette.band(for: peak).color,
                    note: peak.map { ThermalPalette.band(for: $0).label }
                )
                RecapMetric(
                    label: LocalizedCopy.text("Average"),
                    value: avgTemp.map(unit.degrees) ?? "—",
                    tint: ThermalPalette.band(for: avgTemp).color,
                    note: swing.map { LocalizedCopy.format("swing %@", unit.deltaWithUnit($0)) }
                )
                trend
                RecapMetric(
                    label: LocalizedCopy.text("Recorded"),
                    value: coverage > 0 ? Readout.duration(coverage) : "—",
                    tint: .macFanVioletLight,
                    note: coverage > 60 ? LocalizedCopy.format("%d%% of the day", Int(coverageFraction * 100)) : nil
                )
                RecapMetric(
                    label: LocalizedCopy.format("Above %@", unit.degrees(InsightsEngine.hotThresholdCelsius)),
                    value: hotSeconds >= 1 ? Readout.duration(hotSeconds) : "0 min",
                    tint: .macFanAmber
                )
                RecapMetric(
                    label: LocalizedCopy.text("Hot episodes"),
                    value: "\(hotEpisodes)",
                    tint: .macFanCoral
                )
                RecapMetric(
                    label: LocalizedCopy.format("Under %@", unit.degrees(ThermalPalette.violetMinimum)),
                    value: coolShare.map { Readout.percent($0 * 100) } ?? "—",
                    tint: .macFanMint
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedCopy.text("Time in each band")).macFanSectionLabel()
                MiniBandDistributionCanvas(bandFracs: bandFracs).frame(height: 12)
                BandLegend { bandFracs[$0] ?? 0 }.padding(.top, 3)
            }

            if let advice {
                HStack(spacing: 8) {
                    Image(systemName: advice.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(advice.tint)
                    Text(advice.text)
                        .macFanBody()
                        .foregroundStyle(Color.macFanPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(advice.tint.opacity(0.08), in: PixelRect(MacFanMetrics.radiusS))
                .overlay(
                    PixelRect(MacFanMetrics.radiusS)
                        .strokeBorder(advice.tint.opacity(0.18), lineWidth: 1)
                )
            }
        }
        .padding(MacFanMetrics.cardPaddingL)
        .macFanCard(padding: 0, radius: MacFanMetrics.radiusL)
    }

    /// Temperature over fan speed, so a slow response is visible.
    private var trend: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(LocalizedCopy.text("CPU")).foregroundStyle(currentBand.color)
                Text(LocalizedCopy.text("Fans")).foregroundStyle(Color.macFanCyan)
            }
            .macFanSectionLabel()
            Sparkline(values: recentValues, color: currentBand.color, minimumSpan: 4).frame(height: 18)
            Sparkline(values: recentFanEffort, color: .macFanCyan, minimumSpan: 0.15).frame(height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(LocalizedCopy.text("CPU temperature above, fan speed below"))
    }
}

/// Share of the range spent in each temperature band.
private struct MiniBandDistributionCanvas: View {
    let bandFracs: [ThermalBand: Double]

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.macFanTint(0.06)))
            var x: CGFloat = 0
            for band in [ThermalBand.cool, .indigo, .violet, .amber, .hot] {
                let width = size.width * CGFloat(bandFracs[band] ?? 0)
                guard width > 0 else { continue }
                context.fill(Path(CGRect(x: x, y: 0, width: max(2, width), height: size.height)), with: .color(band.color))
                x += width
            }
        }
        .accessibilityHidden(true)
    }
}

private struct InsightSection: View {
    let title: String
    let subtitle: String
    let insights: [Insight]
    let evidence: (Insight) -> TelemetrySample?
    let onSelect: (Insight, TelemetrySample?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                Text(subtitle).macFanCallout().foregroundStyle(Color.macFanMuted)
                Spacer()
            }
            VStack(spacing: 0) {
                ForEach(Array(insights.enumerated()), id: \.element.id) { index, insight in
                    InsightRow(insight: insight) { onSelect(insight, evidence(insight)) }
                    if index < insights.count - 1 {
                        Divider().overlay(Color.macFanTint(0.06)).padding(.leading, 58)
                    }
                }
            }
            .macFanCard(padding: 0, radius: 16)
        }
    }
}

private struct InsightRow: View {
    let insight: Insight
    let action: () -> Void

    private var tint: Color {
        switch insight.severity {
        case .info: .macFanBlue
        case .notice: .macFanAmber
        case .warning: .macFanCoral
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: insight.icon)
                    .macFanHeadline()
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.11), in: PixelRect(10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(insight.title)
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanPrimary)
                    Text(insight.detail)
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(LocalizedCopy.text("Evidence"))
                        .macFanChartTick()
                        .foregroundStyle(Color.macFanMuted)
                    Image(systemName: "chevron.right")
                        .macFanCaption()
                        .foregroundStyle(Color.macFanVioletLight)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .accessibilityIdentifier("insight-row-\(insight.id)")
        .accessibilityLabel(insight.title)
        .accessibilityValue(insight.detail)
        .accessibilityHint(LocalizedCopy.text("Shows the evidence behind this finding"))
    }
}
