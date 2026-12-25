import SwiftUI

/// Identifies a live sensor module for drill-down navigation (new dedicated detail page).
enum SensorModule: String, CaseIterable, Identifiable {
    case processorLoad = "processor"
    case memory
    case processorTemp = "temperature"
    case network
    case disk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .processorLoad: LocalizedCopy.text("Processor Load")
        case .memory: LocalizedCopy.text("Memory")
        case .processorTemp: LocalizedCopy.text("Processor Temperature")
        case .network: LocalizedCopy.text("Network Activity")
        case .disk: LocalizedCopy.text("Disk")
        }
    }

    var icon: String {
        switch self {
        case .processorLoad: "cpu"
        case .memory: "memorychip"
        case .processorTemp: "thermometer.medium"
        case .network: "network"
        case .disk: "internaldrive"
        }
    }
}

/// The design's "Live sensors" modular grid: six Usage-style metric cards
/// mixing host counters with thermal data, each with a compact visualization.
/// Owns its sampler, so nothing polls while the Overview tab is hidden.
struct OverviewModules: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var thermal: ThermalLiveState
    @EnvironmentObject private var control: ControlLiveState
    @EnvironmentObject private var coder: CoderLiveState
    private var model: AppModel { session.model }
    @State private var usage: SystemUsage?
    /// Recent (received, sent) rates for the network mirror bars.
    @State private var networkTrail: [(down: Double, up: Double)] = []
    private let sampler = SystemUsageScheduler.shared
    let isActive: Bool

    /// Optional: when provided, modules become tappable and invoke this with the corresponding module.
    var onSelectModule: ((SensorModule) -> Void)? = nil

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 210, maximum: 340), spacing: 12)]
    }

    /// CPU temperature already has a dedicated summary card and chart on Now.
    private static let overviewModules: [SensorModule] = [.processorLoad, .memory, .network, .disk]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .macFanSubhead()
                    .foregroundStyle(Color.macFanSecondary)
                Text(LocalizedCopy.text("Live metrics"))
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.format("%d active", Self.overviewModules.count))
                    .macFanChartTick()
                    .foregroundStyle(Color.macFanMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.055), lineWidth: 1) }
                if onSelectModule != nil {
                    Text(LocalizedCopy.text("tap for depth"))
                        .macFanChartTick()
                        .foregroundStyle(Color.macFanVioletLight.opacity(0.8))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
                Spacer()
            }
            .padding(.top, 8)

            LazyVGrid(columns: columns, spacing: 12) {
                processorModule
                memoryModule
                networkModule
                diskModule
            }
        }
        .task(id: isActive) {
            guard isActive else { return }
            _ = await sampler.sample()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                let next = await sampler.sample()
                if next != usage {
                    usage = next
                    if let down = next.networkReceivedKBps, let up = next.networkSentKBps {
                        networkTrail.append((down, up))
                        if networkTrail.count > 12 { networkTrail.removeFirst(networkTrail.count - 12) }
                    }
                }
            }
        }
    }

    // MARK: Modules

    private var processorModule: some View {
        MetricModuleCard(
            icon: "cpu",
            iconTint: .macFanSecondary,
            label: LocalizedCopy.text("Processor Load"),
            value: usage.map { String(format: "%.1f", $0.cpuTotalPercent) } ?? "—",
            unit: "%",
            sub: usage.map { LocalizedCopy.format("%d cores active", $0.perCorePercent.count) } ?? LocalizedCopy.text("Sampling…"),
            badge: usage.map { $0.thermalStateRaw == 0 ? LocalizedCopy.text("Nominal") : $0.thermalStateTitle } ?? "…",
            badgeTone: (usage?.thermalStateRaw ?? 0) >= 2 ? .warn : .ok,
            visualization: {
                MiniBars(values: (usage?.perCorePercent ?? []).prefix(12).map { $0 / 100 })
            },
            action: onSelectAction(for: .processorLoad)
        )
    }

    private var memoryModule: some View {
        let swap = usage?.swapUsedBytes ?? 0
        return MetricModuleCard(
            icon: "memorychip",
            iconTint: .macFanSecondary,
            label: LocalizedCopy.text("Memory"),
            value: usage.map { String(format: "%.1f", $0.memoryPercent) } ?? "—",
            unit: "%",
            sub: usage.map { "\(SystemUsageView.gigabytes($0.memoryUsedBytes)) / \(SystemUsageView.gigabytes($0.memoryTotalBytes)) GB" } ?? LocalizedCopy.text("Sampling…"),
            badge: swap > 0 ? LocalizedCopy.format("%d MB swap", Int(Double(swap) / 1_048_576)) : LocalizedCopy.text("No swap"),
            badgeTone: swap > 0 ? .warn : .ok,
            visualization: {
                ArcGauge(fraction: (usage?.memoryPercent ?? 0) / 100, from: .macFanBlue, to: .macFanCyan)
            },
            action: onSelectAction(for: .memory)
        )
    }

    private var networkModule: some View {
        let down = usage?.networkReceivedKBps
        let up = usage?.networkSentKBps
        let total = (down ?? 0) + (up ?? 0)
        return MetricModuleCard(
            icon: "network",
            iconTint: .macFanSecondary,
            label: LocalizedCopy.text("Network Activity"),
            value: down == nil ? "—" : formatRate(total),
            unit: down == nil ? "" : " kb/s",
            sub: down == nil ? LocalizedCopy.text("measuring…") : "↓ \(formatRate(down ?? 0)) · ↑ \(formatRate(up ?? 0)) kb/s",
            badge: LocalizedCopy.text("All interfaces"),
            badgeTone: .neutral,
            visualization: {
                MirrorBars(pairs: networkTrail)
            },
            action: onSelectAction(for: .network)
        )
    }

    private var diskModule: some View {
        let total = usage?.diskTotalBytes ?? 0
        return MetricModuleCard(
            icon: "internaldrive",
            iconTint: .macFanSecondary,
            label: LocalizedCopy.text("Disk"),
            value: usage.map { total > 0 ? String(format: "%.1f", $0.diskPercent) : "—" } ?? "—",
            unit: total > 0 ? "%" : "",
            sub: usage.flatMap { total > 0 ? "\(SystemUsageView.gigabytes($0.diskUsedBytes)) / \(SystemUsageView.gigabytes(total)) GB" : nil } ?? LocalizedCopy.text("capacity unavailable"),
            badge: FileManager.default.displayName(atPath: "/"),
            badgeTone: .neutral,
            visualization: {
                ArcGauge(fraction: (usage?.diskPercent ?? 0) / 100, from: .macFanViolet, to: .macFanVioletLight)
            },
            action: onSelectAction(for: .disk)
        )
    }

    private func onSelectAction(for module: SensorModule) -> (() -> Void)? {
        guard let onSelectModule else { return nil }
        return { onSelectModule(module) }
    }

    private func formatRate(_ kbps: Double) -> String {
        kbps >= 1_024 ? String(format: "%.1f M", kbps / 1_024) : "\(Int(kbps.rounded()))"
    }
}

// MARK: - Module card shell

enum ModuleBadgeTone {
    case ok, warn, purple, neutral

    var color: Color {
        switch self {
        case .ok: .macFanMint
        case .warn: .macFanAmberLight
        case .purple: .macFanVioletLight
        case .neutral: .macFanSecondary
        }
    }
}

struct MetricModuleCard<Viz: View>: View {
    let icon: String
    let iconTint: Color
    let label: String
    let value: String
    let unit: String
    let sub: String
    let badge: String
    let badgeTone: ModuleBadgeTone
    @ViewBuilder let visualization: () -> Viz
    var action: (() -> Void)? = nil

    var body: some View {
        let cardContent = VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .macFanCallout()
                    .foregroundStyle(iconTint)
                Text(label)
                    .macFanLabel(tracking: 0.4)
                    .foregroundStyle(Color.macFanSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .lastTextBaseline, spacing: 1) {
                        Text(value)
                            .macFanNumber(27, weight: .semibold)
                            .foregroundStyle(Color.macFanPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .macFanLiveNumberTransition()
                        Text(unit)
                            .macFanNumber(14, weight: .medium)
                            .foregroundStyle(Color.macFanSecondary)
                    }
                    .animation(.easeOut(duration: 0.22), value: value)
                    Text(sub)
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 7)
                    Text(badge)
                        .macFanChartValue()
                        .monospacedDigit()
                        .foregroundStyle(badgeTone.color)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(badgeTone.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(badgeTone.color.opacity(0.18), lineWidth: 1) }
                        .padding(.top, 11)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                visualization()
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .padding(EdgeInsets(top: 15, leading: 16, bottom: 15, trailing: 16))
        .background(Color.white.opacity(0.032), in: RoundedRectangle(cornerRadius: MacFanMetrics.radiusL, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: MacFanMetrics.radiusL, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue("\(value)\(unit), \(sub), \(badge)")

        if let action {
            return AnyView(
                Button(action: action) {
                    cardContent
                        .contentShape(Rectangle())
                }
                .buttonStyle(MacFanPressableStyle())
                .macFanHoverSpecial()
                .help(LocalizedCopy.text("Tap for detailed view and charts"))
            )
        } else {
            return AnyView(cardContent)
        }
    }
}

// MARK: - Mini visualizations (pure Canvas, no chart framework)

struct MiniBars: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let gap: CGFloat = 2.4
            let barWidth = (size.width - CGFloat(values.count - 1) * gap) / CGFloat(values.count)
            for (index, raw) in values.enumerated() {
                let value = min(max(raw, 0), 1)
                let height = max(2.5, CGFloat(value) * size.height)
                let rect = CGRect(x: CGFloat(index) * (barWidth + gap), y: size.height - height, width: barWidth, height: height)
                context.opacity = 0.5 + value * 0.5
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 1.5),
                    with: .linearGradient(
                        Gradient(colors: [.macFanBlue, .macFanCyan]),
                        startPoint: CGPoint(x: rect.midX, y: size.height),
                        endPoint: CGPoint(x: rect.midX, y: 0)
                    )
                )
            }
            context.opacity = 1
        }
        .frame(width: 76, height: 42)
        .accessibilityHidden(true)
    }
}

/// 280° arc gauge with a centered percentage, as in the design's memory/disk
/// modules.
struct ArcGauge: View {
    let fraction: Double
    let from: Color
    let to: Color
    var size: CGFloat = 58

    private var clamped: Double { min(max(fraction, 0), 1) }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: 0.78)
                .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(126))
            Circle()
                .trim(from: 0, to: 0.78 * clamped)
                .stroke(
                    LinearGradient(colors: [from, to], startPoint: .topLeading, endPoint: .bottomTrailing),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                )
                .rotationEffect(.degrees(126))
            Text("\(Int((clamped * 100).rounded()))%")
                .macFanNumber(12.5, weight: .semibold)
                .foregroundStyle(Color.macFanPrimary)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Mirrored up/down bars for network activity (download above the midline,
/// upload below).
struct MirrorBars: View {
    let pairs: [(down: Double, up: Double)]

    var body: some View {
        Canvas { context, size in
            let mid = size.height / 2
            var midline = Path()
            midline.move(to: CGPoint(x: 0, y: mid))
            midline.addLine(to: CGPoint(x: size.width, y: mid))
            context.stroke(midline, with: .color(Color.white.opacity(0.08)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

            guard !pairs.isEmpty else { return }
            let rates: [Double] = pairs.map { max($0.down, $0.up) }
            let peak: Double = max(rates.max() ?? 1, 1)
            let gap: CGFloat = 2.4
            let count = 12
            let barWidth: CGFloat = (size.width - CGFloat(count - 1) * gap) / CGFloat(count)
            let start = count - pairs.count
            for (offset, pair) in pairs.enumerated() {
                let x: CGFloat = CGFloat(start + offset) * (barWidth + gap)
                let downFraction: CGFloat = CGFloat(pair.down / peak)
                let upFraction: CGFloat = CGFloat(pair.up / peak)
                let downHeight: CGFloat = max(1.5, downFraction * (mid - 1))
                let upHeight: CGFloat = max(1.5, upFraction * (mid - 1))
                let downRect = CGRect(x: x, y: mid - downHeight, width: barWidth, height: downHeight)
                let upRect = CGRect(x: x, y: mid + 1, width: barWidth, height: upHeight)
                context.fill(Path(roundedRect: downRect, cornerRadius: 1), with: .color(Color.macFanCyan.opacity(0.85)))
                context.fill(Path(roundedRect: upRect, cornerRadius: 1), with: .color(Color.macFanBlue.opacity(0.6)))
            }
        }
        .frame(width: 76, height: 44)
        .accessibilityHidden(true)
    }
}
