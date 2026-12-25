import SwiftUI

/// A live metric that opens its own page from the dashboard.
enum SensorModule: String {
    case processorLoad = "processor"
    case memory
    case network
    case disk

    var title: String {
        switch self {
        case .processorLoad: LocalizedCopy.text("Processor Load")
        case .memory: LocalizedCopy.text("Memory")
        case .network: LocalizedCopy.text("Network Activity")
        case .disk: LocalizedCopy.text("Disk")
        }
    }

    var icon: String {
        switch self {
        case .processorLoad: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        }
    }

    /// Disk capacity barely moves, so it has no live trend.
    var chartMetric: SystemChartMetric? {
        switch self {
        case .processorLoad: .cpu
        case .memory: .memory
        case .network: .network
        case .disk: nil
        }
    }

    func quantity(in usage: SystemUsage?) -> Readout.Quantity? {
        guard let usage else { return nil }
        switch self {
        case .processorLoad: return .init(value: Readout.decimal(usage.cpuTotalPercent), unit: "%")
        case .memory: return .init(value: Readout.decimal(usage.memoryPercent), unit: "%")
        case .network: return usage.networkTotalKBps.map { Readout.rate(kilobytesPerSecond: $0) }
        case .disk: return usage.diskTotalBytes > 0 ? .init(value: Readout.decimal(usage.diskPercent), unit: "%") : nil
        }
    }

    func context(in usage: SystemUsage?) -> String {
        guard let usage else { return LocalizedCopy.text("Sampling…") }
        switch self {
        case .processorLoad:
            return LocalizedCopy.format("%d cores active", usage.perCorePercent.count)
        case .memory:
            return LocalizedCopy.format("%@ of %@", Readout.bytes(usage.memoryUsedBytes).text, Readout.bytes(usage.memoryTotalBytes).text)
        case .network:
            guard let down = usage.networkReceivedKBps, let up = usage.networkSentKBps else { return LocalizedCopy.text("measuring…") }
            return "↓ \(Readout.rate(kilobytesPerSecond: down).text) · ↑ \(Readout.rate(kilobytesPerSecond: up).text)"
        case .disk:
            guard usage.diskTotalBytes > 0 else { return LocalizedCopy.text("capacity unavailable") }
            return LocalizedCopy.format("%@ of %@", Readout.bytes(usage.diskUsedBytes).text, Readout.bytes(usage.diskTotalBytes).text)
        }
    }
}

/// The live metrics of the Now page. Owns its sampler, so nothing polls while
/// the page is hidden.
struct OverviewModules: View {
    @State private var usage: SystemUsage?
    /// Recent (received, sent) rates for the network mirror bars.
    @State private var networkTrail: [(down: Double, up: Double)] = []
    private let sampler = SystemUsageScheduler.shared
    let isActive: Bool
    let onSelectModule: (SensorModule) -> Void

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 210, maximum: 340), spacing: 12)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .macFanSubhead()
                    .foregroundStyle(Color.macFanSecondary)
                Text(LocalizedCopy.text("Live metrics"))
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.text("Select a card for its live trend"))
                    .macFanCallout()
                    .foregroundStyle(Color.macFanMuted)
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
            usage = await sampler.primedSample()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                let next = await sampler.sample()
                guard next != usage else { continue }
                usage = next
                if let down = next.networkReceivedKBps, let up = next.networkSentKBps {
                    networkTrail.append((down, up))
                    if networkTrail.count > 12 { networkTrail.removeFirst(networkTrail.count - 12) }
                }
            }
        }
    }

    // MARK: Modules

    private func card<Visualization: View>(
        _ module: SensorModule,
        badge: String,
        tone: ModuleBadgeTone = .neutral,
        @ViewBuilder visualization: @escaping () -> Visualization
    ) -> some View {
        let quantity = module.quantity(in: usage)
        return MetricModuleCard(
            icon: module.icon,
            label: module.title,
            value: quantity?.value ?? "—",
            unit: quantity.map { $0.unit == "%" ? $0.unit : " \($0.unit)" } ?? "",
            sub: module.context(in: usage),
            badge: badge,
            badgeTone: tone,
            visualization: visualization,
            action: { onSelectModule(module) }
        )
        .accessibilityIdentifier("module-\(module.rawValue)")
    }

    private var processorModule: some View {
        card(
            .processorLoad,
            badge: usage?.thermalStateTitle ?? "…",
            tone: (usage?.thermalStateRaw ?? 0) >= 2 ? .warn : .ok
        ) {
            MiniBars(values: (usage?.perCorePercent ?? []).prefix(12).map { $0 / 100 })
        }
    }

    private var memoryModule: some View {
        let swap = usage?.swapUsedBytes ?? 0
        return card(
            .memory,
            badge: swap > 0 ? LocalizedCopy.format("%d MB swap", Int(Double(swap) / 1_048_576)) : LocalizedCopy.text("No swap"),
            tone: swap > 0 ? .warn : .ok
        ) {
            BlockGauge(fraction: (usage?.memoryPercent ?? 0) / 100, tint: .macFanCyan)
        }
    }

    private var networkModule: some View {
        card(.network, badge: LocalizedCopy.text("All interfaces")) { MirrorBars(pairs: networkTrail) }
    }

    private var diskModule: some View {
        card(.disk, badge: FileManager.default.displayName(atPath: "/")) {
            BlockGauge(fraction: (usage?.diskPercent ?? 0) / 100, tint: .macFanVioletLight)
        }
    }
}

// MARK: - Module card shell

enum ModuleBadgeTone {
    case ok, warn, neutral

    var color: Color {
        switch self {
        case .ok: .macFanMint
        case .warn: .macFanAmberLight
        case .neutral: .macFanSecondary
        }
    }
}

struct MetricModuleCard<Viz: View>: View {
    let icon: String
    let label: String
    let value: String
    let unit: String
    let sub: String
    let badge: String
    let badgeTone: ModuleBadgeTone
    @ViewBuilder let visualization: () -> Viz
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            content.contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .macFanHoverSpecial()
        .help(LocalizedCopy.text("Open the live trend"))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .macFanCallout()
                    .foregroundStyle(Color.macFanSecondary)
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
                        .background(badgeTone.color.opacity(0.10), in: PixelRect(6))
                        .overlay { PixelRect(6).strokeBorder(badgeTone.color.opacity(0.18), lineWidth: 1) }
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
        .background(Color.white.opacity(0.032), in: PixelRect(MacFanMetrics.radiusL))
        .overlay { PixelRect(MacFanMetrics.radiusL).strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue("\(value)\(unit), \(sub), \(badge)")
    }
}

// MARK: - Mini visualizations

struct MiniBars: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let slot = size.width / CGFloat(values.count)
            for (index, raw) in values.enumerated() {
                let height = max(2, (min(max(raw, 0), 1) * size.height / 2).rounded() * 2)
                let x = (CGFloat(index) * slot / 2).rounded() * 2
                let next = (CGFloat(index + 1) * slot / 2).rounded() * 2
                context.fill(
                    Path(CGRect(x: x, y: size.height - height, width: max(2, next - x - 2), height: height)),
                    with: .color(.macFanCyan.opacity(0.55 + min(max(raw, 0), 1) * 0.45))
                )
            }
        }
        .frame(width: 76, height: 42)
        .accessibilityHidden(true)
    }
}

/// A level as a stack of blocks filled from the bottom. The card already prints
/// the number, so the gauge does not repeat it.
struct BlockGauge: View {
    let fraction: Double
    let tint: Color
    private static let blocks = 8

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<Self.blocks, id: \.self) { row in
                let level = Double(Self.blocks - 1 - row) / Double(Self.blocks)
                (fraction > level ? tint : Color.white.opacity(0.08)).frame(width: 40, height: 4)
            }
        }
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
            let gap: CGFloat = 2
            let count = 12
            let barWidth: CGFloat = 4
            let start = count - pairs.count
            for (offset, pair) in pairs.enumerated() {
                let x: CGFloat = CGFloat(start + offset) * (barWidth + gap)
                let downFraction: CGFloat = CGFloat(pair.down / peak)
                let upFraction: CGFloat = CGFloat(pair.up / peak)
                let downHeight: CGFloat = max(2, (downFraction * (mid - 2) / 2).rounded() * 2)
                let upHeight: CGFloat = max(2, (upFraction * (mid - 2) / 2).rounded() * 2)
                let downRect = CGRect(x: x, y: mid - downHeight, width: barWidth, height: downHeight)
                let upRect = CGRect(x: x, y: mid + 2, width: barWidth, height: upHeight)
                context.fill(Path(downRect), with: .color(Color.macFanCyan))
                context.fill(Path(upRect), with: .color(Color.macFanBlue))
            }
        }
        .frame(width: 70, height: 44)
        .accessibilityHidden(true)
    }
}
