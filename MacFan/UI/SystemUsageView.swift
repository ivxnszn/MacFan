import Foundation
import SwiftUI

struct SystemUsagePoint: Identifiable, Equatable {
    let timestamp: Date
    let cpu: Double
    let memory: Double
    let gpu: Double?
    /// Download and upload together, in KB/s.
    let network: Double?
    var id: Date { timestamp }
}

struct BatterySessionPoint: Identifiable, Equatable {
    let timestamp: Date
    let percent: Double
    let signedWatts: Double?
    let flowState: BatteryFlowState
    let temperatureCelsius: Double?
    var id: Date { timestamp }
}

enum BatterySessionRules {
    /// A visible-session trend must never draw across a hidden-window gap or
    /// across a change in energy direction. Both would create a convincing but
    /// false slope/rate in the chart.
    static func shouldStartNewSegment(
        previous: BatterySessionPoint?,
        next: BatterySessionPoint,
        maximumGap: TimeInterval = 15
    ) -> Bool {
        guard let previous else { return false }
        let gap = next.timestamp.timeIntervalSince(previous.timestamp)
        return gap <= 0 || gap > maximumGap || previous.flowState != next.flowState
    }
}

private struct SystemUsagePresentation: Equatable {
    var usage: SystemUsage?
    var history: [SystemUsagePoint]
    var cpuSpark: [Double]
    var memorySpark: [Double]
    var gpuSpark: [Double]
    var batterySpark: [Double]
    var batteryHistory: [BatterySessionPoint]

    static let empty = Self(usage: nil, history: [], cpuSpark: [], memorySpark: [], gpuSpark: [], batterySpark: [], batteryHistory: [])
}
@MainActor
final class SystemUsageViewModel: ObservableObject {
    @Published private var presentation = SystemUsagePresentation.empty
    private let sampler: any SystemUsageSampling
    private var runGeneration: UInt = 0

    init(sampler: any SystemUsageSampling = SystemUsageScheduler.shared) {
        self.sampler = sampler
    }

    var usage: SystemUsage? { presentation.usage }
    var history: [SystemUsagePoint] { presentation.history }
    var cpuSpark: [Double] { presentation.cpuSpark }
    var memorySpark: [Double] { presentation.memorySpark }
    var gpuSpark: [Double] { presentation.gpuSpark }
    var batterySpark: [Double] { presentation.batterySpark }
    var batteryHistory: [BatterySessionPoint] { presentation.batteryHistory }

    func run(pollEvery interval: Duration = .seconds(2)) async {
        // Every visible System page owns the newest generation. A rapid
        // leave/re-enter therefore invalidates the cancelled task without
        // allowing an old `isRunning` flag to strand the new page.
        runGeneration &+= 1
        let generation = runGeneration

        // A 160 ms prime is short enough to feel immediate and avoids a false
        // first frame that says 0% CPU and 0 detected cores.
        let first = await sampler.primedSample()
        guard !Task.isCancelled, generation == runGeneration else { return }
        publish(first)
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled, generation == runGeneration else { return }
            let next = await sampler.sample()
            guard !Task.isCancelled, generation == runGeneration else { return }
            publish(next)
        }
    }

    private func publish(_ next: SystemUsage) {
        var history = presentation.history
        var cpuSpark = presentation.cpuSpark
        var memorySpark = presentation.memorySpark
        var gpuSpark = presentation.gpuSpark
        var batterySpark = presentation.batterySpark
        var batteryHistory = presentation.batteryHistory
        let point = SystemUsagePoint(
            timestamp: .now,
            cpu: next.cpuTotalPercent,
            memory: next.memoryPercent,
            gpu: next.gpuPercent,
            network: next.networkTotalKBps
        )
        history.append(point)
        if history.count > 90 { history.removeFirst(history.count - 90) }
        cpuSpark.append(next.cpuTotalPercent)
        memorySpark.append(next.memoryPercent)
        if let gpu = next.gpuPercent { gpuSpark.append(gpu) }
        if let bp = next.batteryPercent,
           let sampledAt = next.batterySampledAt,
           presentation.batteryHistory.last?.timestamp != sampledAt {
            let batteryPoint = BatterySessionPoint(
                timestamp: sampledAt,
                percent: bp,
                signedWatts: next.batterySignedWatts,
                flowState: next.batteryFlowState,
                temperatureCelsius: next.batteryTempC
            )
            if BatterySessionRules.shouldStartNewSegment(previous: batteryHistory.last, next: batteryPoint) {
                batteryHistory.removeAll(keepingCapacity: true)
                batterySpark.removeAll(keepingCapacity: true)
            }
            batterySpark.append(bp)
            batteryHistory.append(batteryPoint)
        }
        if cpuSpark.count > 90 { cpuSpark.removeFirst(cpuSpark.count - 90) }
        if memorySpark.count > 90 { memorySpark.removeFirst(memorySpark.count - 90) }
        if gpuSpark.count > 90 { gpuSpark.removeFirst(gpuSpark.count - 90) }
        if batterySpark.count > 90 { batterySpark.removeFirst(batterySpark.count - 90) }
        if batteryHistory.count > 360 { batteryHistory.removeFirst(batteryHistory.count - 360) }
        let displayedUsage = presentation.usage.flatMap { presentationEquivalent($0, next) ? $0 : nil } ?? next
        presentation = SystemUsagePresentation(
            usage: displayedUsage,
            history: history,
            cpuSpark: cpuSpark,
            memorySpark: memorySpark,
            gpuSpark: gpuSpark,
            batterySpark: batterySpark,
            batteryHistory: batteryHistory
        )
    }

    private func presentationEquivalent(_ lhs: SystemUsage, _ rhs: SystemUsage) -> Bool {
        func bucket(_ value: Double, step: Double) -> Int { Int((value / step).rounded()) }
        return bucket(lhs.cpuTotalPercent, step: 0.5) == bucket(rhs.cpuTotalPercent, step: 0.5)
            && lhs.perCorePercent.map { bucket($0, step: 1) } == rhs.perCorePercent.map { bucket($0, step: 1) }
            && bucket(lhs.memoryPercent, step: 0.2) == bucket(rhs.memoryPercent, step: 0.2)
            && bucket(lhs.gpuPercent ?? -1, step: 0.5) == bucket(rhs.gpuPercent ?? -1, step: 0.5)
            && lhs.swapUsedBytes / 16_777_216 == rhs.swapUsedBytes / 16_777_216
            && lhs.thermalStateRaw == rhs.thermalStateRaw
            && Int(lhs.batteryPercent ?? -1) == Int(rhs.batteryPercent ?? -1)
            && lhs.batteryCharging == rhs.batteryCharging
            && lhs.batteryFlowState == rhs.batteryFlowState
            && lhs.batteryOnExternalPower == rhs.batteryOnExternalPower
            && lhs.batterySampledAt == rhs.batterySampledAt
            && bucket(lhs.batteryWatts ?? -1, step: 0.5) == bucket(rhs.batteryWatts ?? -1, step: 0.5)
            && bucket(lhs.batterySignedWatts ?? -999, step: 0.5) == bucket(rhs.batterySignedWatts ?? -999, step: 0.5)
            && bucket(lhs.batteryHealthPercent ?? -1, step: 0.5) == bucket(rhs.batteryHealthPercent ?? -1, step: 0.5)
            && lhs.batteryCycleCount == rhs.batteryCycleCount
            && bucket(lhs.batteryAdapterWatts ?? -1, step: 1) == bucket(rhs.batteryAdapterWatts ?? -1, step: 1)
            && bucket(lhs.batteryTempC ?? -99, step: 0.5) == bucket(rhs.batteryTempC ?? -99, step: 0.5)
            && bucket(lhs.batteryCurrentMA ?? -99999, step: 50) == bucket(rhs.batteryCurrentMA ?? -99999, step: 50)
            && bucket(lhs.batteryVoltageMV ?? -1, step: 50) == bucket(rhs.batteryVoltageMV ?? -1, step: 50)
            && lhs.diskUsedBytes / 268_435_456 == rhs.diskUsedBytes / 268_435_456
            && bucket(lhs.networkReceivedKBps ?? -1, step: 1) == bucket(rhs.networkReceivedKBps ?? -1, step: 1)
            && bucket(lhs.networkSentKBps ?? -1, step: 1) == bucket(rhs.networkSentKBps ?? -1, step: 1)
            && Int(lhs.uptime / 60) == Int(rhs.uptime / 60)
    }
}

struct SystemUsageView: View {
    @ObservedObject private var viewModel: SystemUsageViewModel
    let isActive: Bool
    @State private var chartMetric: SystemChartMetric = .cpu
    @State private var showsTechnicalDetails = false

    init(viewModel: SystemUsageViewModel, isActive: Bool = true) {
        self.viewModel = viewModel
        self.isActive = isActive
    }

    private var usage: SystemUsage? { viewModel.usage }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusHeader
            SpecsTeaserCard()
                .equatable()

            CPUCoresGrid(perCore: viewModel.usage?.perCorePercent ?? [])
                .equatable()

            primaryMetrics
            activityCard
            secondaryMetrics
            technicalDetails
            Text(LocalizedCopy.text("Live host counters from macOS. Sampling stops when this tab closes; nothing leaves this Mac."))
                .macFanCallout()
                .foregroundStyle(Color.macFanMuted)
        }
        .accessibilityIdentifier("machine-system")
        .task(id: isActive) {
            guard isActive else { return }
            await viewModel.run()
        }
        .onChange(of: usage?.gpuPercent) { _, next in
            if next == nil && chartMetric == .gpu { chartMetric = .cpu }
        }
    }

    private var statusHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: thermalIcon)
                .macFanHeadline()
                .foregroundStyle(thermalColor)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.04), in: PixelRect(10))
            VStack(alignment: .leading, spacing: 2) {
                Text(ThermalStatusCopy.systemHeaderTitle(thermalStateRaw: usage?.thermalStateRaw))
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.format("%@ · uptime %@", usage?.thermalStateTitle ?? LocalizedCopy.text("Sampling"), Self.uptimeText(usage?.uptime ?? 0)))
                    .macFanCallout()
                    .foregroundStyle(Color.macFanSecondary)
            }
            Spacer()
            if let usage {
                Text(LocalizedCopy.format("Load average %.2f", usage.loadAverage))
                    .macFanCallout()
                    .monospacedDigit()
                    .foregroundStyle(Color.macFanMuted)
            }
        }
        .padding(13)
        .background(Color.white.opacity(0.025), in: PixelRect(12))
        .overlay { PixelRect(12).strokeBorder(Color.white.opacity(0.055), lineWidth: 1) }
    }

    private var primaryMetrics: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 340), spacing: 11)], spacing: 11) {
            SystemMetricCard(
                title: LocalizedCopy.text("Processor"),
                icon: "cpu",
                value: usage.map { "\(Int($0.cpuTotalPercent.rounded()))" } ?? "—",
                unit: "%",
                detail: usage.map { LocalizedCopy.format("%d cores · load %.2f", $0.perCorePercent.count, $0.loadAverage) } ?? LocalizedCopy.text("Sampling…"),
                fraction: (usage?.cpuTotalPercent ?? 0) / 100,
                color: .macFanBlue,
                sparkValues: viewModel.cpuSpark,
                isSelected: chartMetric == .cpu,
                action: { selectMetric(.cpu) }
            )
            SystemMetricCard(
                title: LocalizedCopy.text("Memory"),
                icon: "memorychip",
                value: usage.map { "\(Int($0.memoryPercent.rounded()))" } ?? "—",
                unit: "%",
                detail: usage.map { LocalizedCopy.format("%@ of %@", Readout.bytes($0.memoryUsedBytes).text, Readout.bytes($0.memoryTotalBytes).text) } ?? LocalizedCopy.text("Sampling…"),
                fraction: (usage?.memoryPercent ?? 0) / 100,
                color: .macFanCyan,
                sparkValues: viewModel.memorySpark,
                isSelected: chartMetric == .memory,
                action: { selectMetric(.memory) }
            )
            if usage?.gpuPercent != nil {
                SystemMetricCard(
                    title: LocalizedCopy.text("Graphics"),
                    icon: "rectangle.3.group",
                    value: usage?.gpuPercent.map { "\(Int($0.rounded()))" } ?? "—",
                    unit: "%",
                    detail: LocalizedCopy.text("Apple GPU utilization"),
                    fraction: (usage?.gpuPercent ?? 0) / 100,
                    color: .macFanVioletLight,
                    sparkValues: viewModel.gpuSpark,
                    isSelected: chartMetric == .gpu,
                    action: { selectMetric(.gpu) }
                )
            }
            ThermalPressureCard(state: usage?.thermalStateRaw ?? 0, title: usage?.thermalStateTitle ?? LocalizedCopy.text("Sampling"))
        }
    }

    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedCopy.text("Session activity"))
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanPrimary)
                    Text(LocalizedCopy.format("%@ · timestamped while System is visible", chartMetric.title))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanMuted)
                }
                Spacer()
                Label(LocalizedCopy.text("Select a metric card above"), systemImage: "cursorarrow.click.2")
                    .macFanCaption()
                    .foregroundStyle(Color.macFanSecondary)
            }
            SystemSessionChart(points: viewModel.history, metric: chartMetric)
                .frame(height: 150)
        }
        .macFanCard(padding: 15, radius: 14)
    }

    private var secondaryMetrics: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 390), spacing: 11)], spacing: 11) {
            SecondarySystemCard(
                title: LocalizedCopy.text("Network"),
                icon: "network",
                primary: Readout.rate(kilobytesPerSecond: usage?.networkTotalKBps ?? 0).text,
                detail: "↓ \(Readout.rate(kilobytesPerSecond: usage?.networkReceivedKBps ?? 0).text) · ↑ \(Readout.rate(kilobytesPerSecond: usage?.networkSentKBps ?? 0).text)",
                color: .macFanBlue
            )
            SystemBatteryLink(
                percent: usage?.batteryPercent,
                flowState: usage?.batteryFlowState ?? .unknown,
                signedWatts: usage?.batterySignedWatts,
                health: usage?.batteryHealthPercent
            )
            SecondarySystemCard(
                title: LocalizedCopy.text("Storage"),
                icon: "internaldrive",
                primary: usage.map { $0.diskTotalBytes > 0 ? LocalizedCopy.format("%d%% used", Int($0.diskPercent.rounded())) : LocalizedCopy.text("Unavailable") } ?? LocalizedCopy.text("Sampling…"),
                detail: usage.map { LocalizedCopy.format("%@ of %@", Readout.bytes($0.diskUsedBytes).text, Readout.bytes($0.diskTotalBytes).text) } ?? LocalizedCopy.text("Reading capacity…"),
                color: .macFanIndigo
            )
        }
    }

    private var technicalDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) { showsTechnicalDetails.toggle() }
            } label: {
                HStack {
                    Text(LocalizedCopy.text("Technical details"))
                        .macFanSubhead()
                        .foregroundStyle(Color.macFanPrimary)
                    Text(LocalizedCopy.text("swap, load and exact counters"))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanMuted)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .macFanChartTick()
                        .foregroundStyle(Color.macFanMuted)
                        .rotationEffect(.degrees(showsTechnicalDetails ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(MacFanPressableStyle())

            if showsTechnicalDetails, let usage {
                Divider().overlay(Color.white.opacity(0.05))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], alignment: .leading, spacing: 10) {
                    technicalMetric(LocalizedCopy.text("Load average"), Readout.decimal(usage.loadAverage, digits: 2))
                    technicalMetric(LocalizedCopy.text("Swap used"), Readout.bytes(usage.swapUsedBytes).text)
                    technicalMetric(LocalizedCopy.text("Memory used"), Readout.bytes(usage.memoryUsedBytes).text)
                    technicalMetric(LocalizedCopy.text("Disk used"), Readout.bytes(usage.diskUsedBytes).text)
                    technicalMetric(LocalizedCopy.text("Download"), Readout.rate(kilobytesPerSecond: usage.networkReceivedKBps ?? 0).text)
                    technicalMetric(LocalizedCopy.text("Upload"), Readout.rate(kilobytesPerSecond: usage.networkSentKBps ?? 0).text)
                    technicalMetric(LocalizedCopy.text("Uptime"), Self.uptimeText(usage.uptime))
                    technicalMetric(LocalizedCopy.text("Thermal state"), usage.thermalStateTitle)
                    if let bp = usage.batteryPercent { technicalMetric(LocalizedCopy.text("Battery level"), "\(Int(bp.rounded()))%") }
                    if let bw = usage.batteryWatts { technicalMetric(LocalizedCopy.text("Battery power"), Readout.watts(bw)) }
                    if let bc = usage.batteryCurrentMA { technicalMetric(LocalizedCopy.text("Current"), "\(Int(bc.rounded())) mA") }
                    if let bv = usage.batteryVoltageMV { technicalMetric(LocalizedCopy.text("Voltage"), "\(Readout.decimal(bv / 1_000, digits: 2)) V") }
                    if let bh = usage.batteryHealthPercent { technicalMetric(LocalizedCopy.text("Battery health"), "\(Int(bh.rounded()))%") }
                    if let bc = usage.batteryCycleCount { technicalMetric(LocalizedCopy.text("Battery cycles"), "\(bc)") }
                    if let ba = usage.batteryAdapterWatts { technicalMetric(LocalizedCopy.text("Adapter power"), "\(Int(ba)) W") }
                }
                .transition(.opacity)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.025), in: PixelRect(12))
        .overlay { PixelRect(12).strokeBorder(Color.white.opacity(0.055), lineWidth: 1) }
    }

    private func technicalMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).macFanChartTick().foregroundStyle(Color.macFanMuted)
            Text(value).macFanNumber(12).foregroundStyle(Color.macFanPrimary).macFanLiveNumberTransition()
        }
        .animation(.easeOut(duration: 0.18), value: value)
    }

    private func selectMetric(_ metric: SystemChartMetric) {
        guard chartMetric != metric else { return }
        chartMetric = metric
        MacFanHaptics.tick()
    }

    private var thermalIcon: String {
        switch usage?.thermalStateRaw ?? 0 {
        case 2...: "exclamationmark.triangle.fill"
        case 1: "thermometer.medium"
        default: "checkmark.circle.fill"
        }
    }

    private var thermalColor: Color {
        switch usage?.thermalStateRaw ?? 0 {
        case 2...: .macFanCoral
        case 1: .macFanAmberLight
        default: .macFanMint
        }
    }

    static func uptimeText(_ uptime: TimeInterval) -> String {
        let hours = Int(uptime) / 3_600
        return hours >= 24 ? "\(hours / 24)d \(hours % 24)h" : "\(hours)h \((Int(uptime) % 3_600) / 60)m"
    }
}

private struct SystemMetricCard: View {
    let title: String
    let icon: String
    let value: String
    let unit: String
    let detail: String
    let fraction: Double
    let color: Color
    let sparkValues: [Double]
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(title).macFanSubhead().foregroundStyle(Color.macFanSecondary)
                    Spacer()
                    if isSelected {
                        Text(LocalizedCopy.text("CHART"))
                            .macFanLabel(tracking: 0.45)
                            .foregroundStyle(color)
                    }
                    Image(systemName: icon).macFanCallout().foregroundStyle(color)
                }
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(value).macFanHeroNumeric(size: 32).foregroundStyle(Color.macFanPrimary).macFanLiveNumberTransition()
                    Text(unit).macFanNumber(15, weight: .medium).foregroundStyle(Color.macFanSecondary)
                }
                .padding(.top, 8)
                Text(detail).macFanCallout().foregroundStyle(Color.macFanSecondary).lineLimit(1).padding(.top, 5)
                Sparkline(values: sparkValues, color: color).frame(height: 28).padding(.top, 9)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        PixelRect(4).fill(Color.white.opacity(0.055))
                        if fraction > 0 {
                            PixelRect(4).fill(color.opacity(0.85)).frame(width: proxy.size.width * min(max(fraction, 0), 1))
                        }
                    }
                }
                .frame(height: 4)
                .padding(.top, 8)
            }
            .macFanCard(padding: 14, radius: 13)
            .overlay {
                PixelRect(13)
                    .strokeBorder(isSelected ? color.opacity(0.45) : .clear, lineWidth: 1)
            }
            .contentShape(PixelRect(13))
        }
        .buttonStyle(MacFanPressableStyle())
        .accessibilityLabel("\(title), \(value)\(unit), \(detail)")
        .accessibilityHint(isSelected ? LocalizedCopy.text("Showing this metric in the session chart") : LocalizedCopy.text("Show this metric in the session chart"))
    }
}

private struct ThermalPressureCard: View {
    let state: Int
    let title: String
    private var color: Color { state >= 2 ? .macFanCoral : state == 1 ? .macFanAmberLight : .macFanMint }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(LocalizedCopy.text("Thermal pressure")).macFanSubhead().foregroundStyle(Color.macFanSecondary)
                Spacer()
                Image(systemName: state == 0 ? "checkmark.circle" : "thermometer.sun")
                    .macFanCallout().foregroundStyle(color)
            }
            Text(title).macFanNumber(28, weight: .semibold).foregroundStyle(color).padding(.top, 10)
            Text(state == 0 ? LocalizedCopy.text("No performance limiting reported") : LocalizedCopy.text("macOS may be limiting performance"))
                .macFanCallout().foregroundStyle(Color.macFanSecondary).padding(.top, 7)
            Spacer(minLength: 15)
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { index in
                    PixelRect(4).fill(index <= state ? color : Color.white.opacity(0.055)).frame(height: 4)
                }
            }
        }
        .macFanCard(padding: 14, radius: 13)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(LocalizedCopy.format("Thermal pressure %@", title))
    }
}

private struct SecondarySystemCard: View {
    let title: String
    let icon: String
    let primary: String
    let detail: String
    let color: Color

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .macFanSubhead()
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(Color.white.opacity(0.04), in: PixelRect(8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).macFanChartTick().foregroundStyle(Color.macFanMuted)
                Text(primary).macFanNumber(15, weight: .semibold).foregroundStyle(Color.macFanPrimary).macFanLiveNumberTransition()
                Text(detail).macFanCallout().foregroundStyle(Color.macFanSecondary).lineLimit(1)
            }
            .animation(.easeOut(duration: 0.22), value: primary)
            Spacer()
        }
        .padding(13)
        .background(Color.white.opacity(0.025), in: PixelRect(12))
        .overlay { PixelRect(12).strokeBorder(Color.white.opacity(0.055), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// The battery at a glance. Its full workspace sits further down the page.
private struct SystemBatteryLink: View {
    let percent: Double?
    let flowState: BatteryFlowState
    let signedWatts: Double?
    let health: Double?

    private var tint: Color {
        switch flowState {
        case .charging: .macFanMint
        case .discharging: .macFanVioletLight
        case .connectedIdle: .macFanCyan
        case .unknown: .macFanMuted
        }
    }

    private var flowText: String {
        guard let signedWatts else { return flowState.title }
        if abs(signedWatts) < 0.05 { return flowState.title }
        return "\(flowState.title) · \(signedWatts > 0 ? "+" : "−")\(Readout.watts(abs(signedWatts)))"
    }

    private var batterySymbol: String {
        guard flowState != .charging else { return "bolt.fill" }
        switch percent ?? 100 {
        case ..<25: return "battery.25"
        case ..<50: return "battery.50"
        case ..<75: return "battery.75"
        default: return "battery.100"
        }
    }

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: batterySymbol)
                .macFanTitle2().foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.11), in: PixelRect(11))
            VStack(alignment: .leading, spacing: 5) {
                Text(LocalizedCopy.text("Battery")).macFanSubhead().foregroundStyle(Color.macFanSecondary)
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    Text(percent.map { "\(Int($0.rounded()))%" } ?? "—")
                        .macFanNumber(24, weight: .semibold)
                        .foregroundStyle(Color.macFanPrimary)
                        .macFanLiveNumberTransition()
                    if let health {
                        Text(LocalizedCopy.format("· %d%% health", Int(health.rounded())))
                            .macFanCaption().foregroundStyle(Color.macFanMuted)
                    }
                }
                Text(flowText).macFanCaption().foregroundStyle(tint).lineLimit(1)
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
        .background(Color.white.opacity(0.028), in: PixelRect(13))
        .overlay { PixelRect(13).strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(LocalizedCopy.format("Battery, %@", flowText))
    }
}

struct SpecsTeaserCard: View, Equatable {
    private let specs = fetchMacSpecs()

    static func == (lhs: SpecsTeaserCard, rhs: SpecsTeaserCard) -> Bool { true } // static cached content; identity is global

    var body: some View {
            VStack(alignment: .leading, spacing: MacFanMetrics.spacingS) {
                HStack(spacing: 8) {
                    Image(systemName: "applelogo")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.macFanPrimary)
                    Text(LocalizedCopy.text("This Mac"))
                        .macFanSubhead()
                        .foregroundStyle(Color.macFanSecondary)
                    Spacer()
                }

                Text(specs.name)
                    .macFanTitle2()
                    .foregroundStyle(Color.macFanPrimary)
                    .lineLimit(1)

                HStack(spacing: 14) {
                    HStack(spacing: 4) {
                        Image(systemName: "cpu")
                            .macFanCaption()
                            .foregroundStyle(Color.macFanBlue)
                        let cLabel: String = (specs.cpuPCores > 0 && specs.cpuECores > 0)
                            ? "\(specs.cpuPCores)P + \(specs.cpuECores)E"
                            : "\(specs.physicalCores)P/\(specs.logicalCores)L"
                        Text(cLabel)
                            .macFanNumber(11, weight: .semibold)
                            .foregroundStyle(Color.macFanPrimary)
                            .contentTransition(.numericText())
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "memorychip")
                            .macFanCaption()
                            .foregroundStyle(Color.macFanCyan)
                        Text("\(specs.memoryGB) \(LocalizedCopy.text("GB"))")
                            .macFanNumber(11, weight: .semibold)
                            .foregroundStyle(Color.macFanPrimary)
                    }
                    if let gc = specs.gpuCores, gc > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "rectangle.3.group")
                                .macFanCaption()
                                .foregroundStyle(Color.macFanVioletLight)
                            Text(LocalizedCopy.format("%d-core GPU", gc))
                                .macFanNumber(11, weight: .semibold)
                                .foregroundStyle(Color.macFanPrimary)
                        }
                    }
                    if let mhz = specs.maxCPUMHz, mhz > 500 {
                        HStack(spacing: 4) {
                            Image(systemName: "gauge")
                                .macFanCaption()
                                .foregroundStyle(Color.macFanVioletLight)
                            let ghz = Double(mhz) / 1000.0
                            let f = Readout.decimal(ghz)
                            Text("\(f) GHz")
                                .macFanNumber(11, weight: .semibold)
                                .foregroundStyle(Color.macFanPrimary)
                        }
                    }
                    if let cacheMB = specs.l2CacheMB, cacheMB > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "square.stack.3d.up")
                                .macFanCaption()
                                .foregroundStyle(Color.macFanVioletLight)
                            Text("L2 \(cacheMB) \(LocalizedCopy.text("MB"))")
                                .macFanNumber(11, weight: .semibold)
                                .foregroundStyle(Color.macFanPrimary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .macFanCard(padding: MacFanMetrics.cardPadding, radius: MacFanMetrics.radiusL)
        .accessibilityLabel(LocalizedCopy.text("Hardware specifications for this Mac"))
    }
}

struct CPUCoresGrid: View, Equatable {
    let perCore: [Double]

    static func == (lhs: CPUCoresGrid, rhs: CPUCoresGrid) -> Bool {
        // Bucket to 1% to avoid micro jitter causing redraws at high refresh.
        func b(_ v: Double) -> Int { Int(v.rounded()) }
        return lhs.perCore.count == rhs.perCore.count &&
            zip(lhs.perCore, rhs.perCore).allSatisfy { b($0) == b($1) }
    }

    var body: some View {
        if !perCore.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(LocalizedCopy.text("CPU CORES"))
                    .macFanSectionLabel()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58))], spacing: 6) {
                    ForEach(Array(perCore.enumerated()), id: \.offset) { idx, pct in
                        VStack(spacing: 2) {
                            Text("C\(idx)").macFanCaption().foregroundStyle(Color.macFanMuted)
                            ZStack(alignment: .bottom) {
                                Color.macFanStroke.opacity(0.3)
                                Color.macFanBlue.frame(height: 24 * (pct / 100))
                            }
                            .frame(height: 24)
                            .clipShape(PixelRect(3))
                            Text("\(Int(pct))%")
                                .macFanCaption()
                                .foregroundStyle(pct > 80 ? Color.macFanCoral : Color.macFanPrimary)
                        }
                        .macFanHoverSpecial()
                    }
                }
            }
        } else { EmptyView() }
    }
}
