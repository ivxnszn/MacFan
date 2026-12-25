import SwiftUI

/// One live metric in depth: its value, how it moved since the page opened, and
/// what to look at next to it.
struct LiveModuleDetailPage: View {
    let module: SensorModule
    /// The reading the dashboard already holds, shown until this page has its own.
    let initialUsage: SystemUsage?
    let isActive: Bool
    let onClose: () -> Void

    @StateObject private var live = SystemUsageViewModel()

    private var usage: SystemUsage? { live.usage ?? initialUsage }

    var body: some View {
        VStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
            header
            reading
            if let metric = module.chartMetric {
                SystemSessionChart(points: live.history, metric: metric)
                    .frame(height: 168)
                extremes(of: metric)
                if module == .processorLoad, let cores = usage?.perCorePercent {
                    CPUCoresGrid(perCore: cores).equatable()
                }
            } else {
                diskCapacity
            }
        }
        .padding(12)
        .background(Color.macFanSurface.opacity(0.6), in: PixelRect(MacFanMetrics.radiusL))
        .overlay { PixelRect(MacFanMetrics.radiusL).strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live-module-detail")
        .task(id: isActive) {
            guard isActive else { return }
            await live.run()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                    Text(LocalizedCopy.text("Live metrics"))
                }
                .macFanCallout()
                .foregroundStyle(Color.macFanVioletLight)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.04), in: PixelRect(4))
                .contentShape(Rectangle())
            }
            .buttonStyle(MacFanPressableStyle())
            .keyboardShortcut(.cancelAction)
            .help(LocalizedCopy.text("Close detail view"))
            .accessibilityIdentifier("live-module-back")

            Image(systemName: module.icon)
                .macFanHeadline()
                .foregroundStyle(Color.macFanSecondary)
            Text(module.title)
                .macFanTitle2()
                .foregroundStyle(Color.macFanPrimary)
            Spacer()
        }
    }

    private var reading: some View {
        let quantity = module.quantity(in: usage)
        return HStack(alignment: .lastTextBaseline, spacing: 8) {
            Text(quantity?.value ?? "—")
                .macFanHeroNumeric(size: 48)
                .foregroundStyle(Color.macFanPrimary)
                .macFanLiveNumberTransition()
            Text(quantity?.unit ?? "")
                .macFanNumber(18, weight: .medium)
                .foregroundStyle(Color.macFanSecondary)
            Spacer(minLength: 12)
            Text(module.context(in: usage))
                .macFanSubhead()
                .foregroundStyle(Color.macFanSecondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func extremes(of metric: SystemChartMetric) -> some View {
        let values = live.history.compactMap(metric.value(of:))
        let average = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                figure(LocalizedCopy.text("MIN"), values.min().map(metric.text))
                figure(LocalizedCopy.text("AVG"), average.map(metric.text))
                figure(LocalizedCopy.text("MAX"), values.max().map(metric.text))
            }
            Text(LocalizedCopy.text("Measured since you opened this page."))
                .macFanCallout()
                .foregroundStyle(Color.macFanMuted)
        }
    }

    @ViewBuilder
    private var diskCapacity: some View {
        if let usage, usage.diskTotalBytes > 0 {
            PixelBar(fraction: usage.diskPercent / 100, tint: usage.diskPercent >= 90 ? .macFanAmber : .macFanVioletLight, height: 16)
            HStack(spacing: 10) {
                figure(LocalizedCopy.text("USED"), Readout.bytes(usage.diskUsedBytes).text)
                figure(LocalizedCopy.text("FREE"), Readout.bytes(usage.diskTotalBytes - min(usage.diskUsedBytes, usage.diskTotalBytes)).text)
                figure(LocalizedCopy.text("CAPACITY"), Readout.bytes(usage.diskTotalBytes).text)
            }
        }
    }

    private func figure(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).macFanLabel(tracking: 0.35).foregroundStyle(Color.macFanMuted)
            Text(value ?? "—").macFanNumber(18, weight: .semibold).foregroundStyle(Color.macFanPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.028), in: PixelRect(MacFanMetrics.radius))
        .accessibilityElement(children: .combine)
    }
}
