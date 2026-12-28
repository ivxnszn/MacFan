import SwiftUI

/// The first page: how the Mac is, how hard it works, and who asks for it. With
/// the pointer on the picture every number becomes the one of that moment.
struct NowPage: View {
    let router: DashboardRouter

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VerdictRow(router: router)
            HStack(alignment: .top, spacing: 48) {
                VStack(alignment: .leading, spacing: 28) {
                    LoadFigures(router: router)
                    PortChips { router.selectedTab = .projects }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HeatingRows(router: router).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, PanoramaLayout.margin)
        .padding(.top, 14)
    }
}

/// CPU, GPU, memory and power, each with its last ten minutes.
private struct LoadFigures: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter

    var body: some View {
        let isPast = router.panorama.cursor != nil, moment = router.panorama.moment, trail = thermal.vitalsTrail
        let live = router.systemSession.usage.map(PopoverVitals.init)
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(LocalizedCopy.text("Load"))
            Button { router.selectedTab = .mac } label: {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Vital.all(live, watts: coder.systemWatts)) { vital in
                        let series = trail.series(vital.series), value = isPast ? past(vital.id, moment) : vital.value
                        VStack(alignment: .leading, spacing: 8) {
                            Figure(value ?? "—", unit: value == nil ? "" : vital.unit, size: .large)
                            StepCurve(values: series, ceiling: vital.top(of: series), tint: theme.ink.opacity(0.62)).frame(height: 24).opacity(isPast ? 0.3 : 1)
                            Text(vital.name).font(.system(size: 13)).foregroundStyle(theme.label).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(LocalizedCopy.text("Show every reading of this Mac"))
            .accessibilityIdentifier("now-vitals")
        }
    }

    private func past(_ id: String, _ moment: Moment?) -> String? {
        let value = switch id {
        case "cpu": moment?.cpuPercent
        case "gpu": moment?.gpuPercent
        case "memory": moment?.memoryPercent
        default: moment?.watts
        }
        return value.map { "\(Int($0.rounded()))" }
    }
}

/// Who draws the power, now or at the moment under the pointer.
private struct HeatingRows: View {
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    private static let limit = 5

    private struct Row: Identifiable, Equatable {
        let name: String
        let process: String
        let watts: Double
        var id: String { name }
    }

    var body: some View {
        let isPast = router.panorama.cursor != nil, rows = rows(isPast), top = rows.map(\.watts).max() ?? 1
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(LocalizedCopy.text(isPast ? "What was heating" : "What is heating"))
            if rows.isEmpty {
                let isMeasuring = !isPast && !coder.projectEnergy.contains { $0.watts != nil }
                Remark(isPast && router.panorama.moment == nil ? "—" : LocalizedCopy.text(isMeasuring ? "Measuring…" : "Nothing stands out.")).frame(height: 32)
            }
            ForEach(rows) { row in
                Button { router.selectedTab = .projects } label: {
                    ProjectLine(name: row.name, process: row.process, watts: row.watts, top: top)
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityIdentifier("now-project-\(row.name)")
            }
        }
    }

    private func rows(_ isPast: Bool) -> [Row] {
        guard isPast else {
            return ProjectEnergyGrouping.heating(coder.projectEnergy, limit: Self.limit).map { Row(name: $0.project, process: $0.topProcess, watts: $0.watts ?? 0) }
        }
        return (router.panorama.moment?.projects ?? []).map { Row(name: $0.name, process: $0.process, watts: $0.watts) }
    }
}

/// A project, its busiest process, and its watts, counted in blocks.
struct ProjectLine: View {
    @Environment(\.pixelTheme) private var theme
    let name: String
    let process: String
    /// Nil when this process did not let itself be measured.
    let watts: Double?
    let top: Double

    var body: some View {
        HStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if process != name { Text(process).font(.system(size: 12)).foregroundStyle(theme.label).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let watts {
                WattBar(watts: watts, top: top).frame(maxWidth: 150)
                // Room for "88,8 W" in the wider of the two faces.
                Figure(Readout.decimal(watts), unit: "W").frame(width: 80, alignment: .trailing)
            } else {
                Text(LocalizedCopy.text("not measured")).font(.system(size: 13)).foregroundStyle(theme.label)
            }
        }
        .frame(height: 32)
        .accessibilityElement(children: .combine)
        .help(process == name ? name : "\(name) · \(process)")
    }
}

/// The local servers, one press away.
private struct PortChips: View {
    @Environment(CoderLiveState.self) private var coder
    let showAll: () -> Void

    var body: some View {
        let ports = coder.listeningPorts
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(LocalizedCopy.text("Open ports"))
            if ports.isEmpty { Remark(LocalizedCopy.text("No local server is listening.")) }
            ViewThatFits(in: .horizontal) {
                ForEach([6, 5, 4, 3, 2, 1], id: \.self) { count in
                    if count <= max(1, ports.count), !ports.isEmpty { row(ports, showing: count) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("now-ports")
    }

    private func row(_ ports: [ListeningPort], showing count: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(ports.prefix(count)) { port in
                SmallButton(":\(port.port)  \(port.owner)") { if !port.open() { showAll() } }
                    .help(port.opensInBrowser ? LocalizedCopy.format("%@ · open in the browser", port.owner) : LocalizedCopy.format("%@ · show in Projects", port.owner))
                    .accessibilityLabel(LocalizedCopy.format("Port %@, %@", String(port.port), port.owner))
            }
            if ports.count > count { SmallButton("+\(ports.count - count)", action: showAll).accessibilityLabel(LocalizedCopy.text("Show every open port")) }
        }
    }
}

extension ListeningPort {
    /// False when a browser would get no answer from it.
    @MainActor
    @discardableResult
    func open() -> Bool {
        guard opensInBrowser, let url = URL(string: "http://localhost:\(port)") else { return false }
        return NSWorkspace.shared.open(url)
    }
}
