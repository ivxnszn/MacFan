import AppKit
import SwiftUI

struct CoderDiagnosticsView: View {
    @ObservedObject var journal: ThrottleJournal
    @ObservedObject var builds: BuildReplayDetector
    let groups: [ProjectEnergyGroup]
    let ports: [ListeningPort]
    let systemWatts: Double?
    let onTerminate: (ListeningPort) -> Void
    let onExportProfile: () -> Void
    @State private var pendingPort: ListeningPort?

    var body: some View {
        VStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
            HStack {
                Text(LocalizedCopy.text("Coder diagnostics")).macFanTitle2().foregroundStyle(Color.macFanPrimary)
                Spacer()
                Button(LocalizedCopy.text("Export Mac profile"), action: onExportProfile)
                    .accessibilityIdentifier("coder-export-profile")
            }
            Text(journal.summary)
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
                .accessibilityIdentifier("coder-throttle-summary")

            HStack(spacing: 12) {
                metric(LocalizedCopy.text("System power"), systemWatts.map { String(format: "%.1f W", $0) } ?? LocalizedCopy.text("Unavailable"))
                metric(LocalizedCopy.text("Projects"), "\(groups.count)")
                metric(LocalizedCopy.text("Listening ports"), "\(ports.count)")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedCopy.text("Who is heating")).macFanSectionLabel()
                if groups.isEmpty {
                    Text(LocalizedCopy.text("No process energy samples yet.")).macFanCallout().foregroundStyle(Color.macFanSecondary)
                } else {
                    ForEach(groups.prefix(8)) { group in
                        HStack {
                            Text(group.project).macFanSubhead().foregroundStyle(Color.macFanPrimary)
                            Spacer()
                            Text(energyText(group))
                                .macFanCaption()
                                .foregroundStyle(Color.macFanSecondary)
                        }
                        .accessibilityIdentifier("coder-project-\(group.project)")
                    }
                }
            }
            .macFanCard(padding: 14, radius: 14)

            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedCopy.text("Open ports")).macFanSectionLabel()
                if ports.isEmpty {
                    Text(LocalizedCopy.text("No listening ports reported for visible processes."))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                } else {
                    ForEach(ports.prefix(12)) { port in
                        HStack {
                            Text("\(port.port)").macFanNumber(13, weight: .semibold).foregroundStyle(Color.macFanPrimary)
                            Text(port.processName).macFanCallout().foregroundStyle(Color.macFanSecondary)
                            if let project = port.project {
                                Text(project).macFanCaption().foregroundStyle(Color.macFanMuted)
                            }
                            Spacer()
                            Button(LocalizedCopy.text("Open")) { open(port) }
                                .accessibilityIdentifier("coder-port-open-\(port.port)")
                                .accessibilityLabel(LocalizedCopy.format("Open port %d in the browser", port.port))
                            Button(LocalizedCopy.text("Stop")) { pendingPort = port }
                                .accessibilityIdentifier("coder-port-stop-\(port.port)")
                                .accessibilityLabel(LocalizedCopy.format("Stop %@ on port %d", port.processName, port.port))
                        }
                    }
                }
            }
            .macFanCard(padding: 14, radius: 14)

            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedCopy.text("Build replay")).macFanSectionLabel()
                if builds.visibleBuilds.isEmpty {
                    Text(LocalizedCopy.text("No build has been observed in this session."))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                } else {
                    ForEach(builds.visibleBuilds.suffix(5).reversed()) { build in
                        Text(buildLine(build))
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                    }
                }
            }
            .macFanCard(padding: 14, radius: 14)
        }
        .confirmationDialog(
            LocalizedCopy.text("Stop this process?"),
            isPresented: Binding(get: { pendingPort != nil }, set: { if !$0 { pendingPort = nil } }),
            titleVisibility: .visible
        ) {
            Button(LocalizedCopy.text("Send stop signal"), role: .destructive) {
                if let pendingPort { onTerminate(pendingPort) }
                pendingPort = nil
            }
            Button(LocalizedCopy.text("Keep running"), role: .cancel) { pendingPort = nil }
        } message: {
            Text(LocalizedCopy.text("MacFan sends SIGTERM only to a process you own, and only if its start time still matches."))
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).macFanCaption().foregroundStyle(Color.macFanMuted)
            Text(value).macFanHeadline().foregroundStyle(Color.macFanPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .macFanCard(padding: 12, radius: 12)
    }

    private func energyText(_ group: ProjectEnergyGroup) -> String {
        let joules = Double(group.energyNanojoules) / 1_000_000_000
        if group.unmeasuredCount > 0 {
            return LocalizedCopy.format("%.2f J · %d unmeasured", joules, group.unmeasuredCount)
        }
        return LocalizedCopy.format("%.2f J · %d processes", joules, group.processCount)
    }

    private func buildLine(_ build: BuildReplay) -> String {
        let duration = CoderDiagnostics.durationText((build.endedAt ?? .now).timeIntervalSince(build.startedAt))
        let peak = build.peakCelsius.map { TemperatureUnit.current.degreesWithUnit($0) } ?? "—"
        return LocalizedCopy.format("%@ · %@ · peak %@", build.processNames.joined(separator: ", "), duration, peak)
    }

    private func open(_ port: ListeningPort) {
        guard let url = URL(string: "http://127.0.0.1:\(port.port)") else { return }
        NSWorkspace.shared.open(url)
    }
}
