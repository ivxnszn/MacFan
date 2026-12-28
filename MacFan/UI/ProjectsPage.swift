import AppKit
import SwiftUI

/// What a developer comes for: who uses the power, what was built, and which
/// servers are still open.
struct ProjectsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    @State private var pendingPort: ListeningPort?

    var body: some View {
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 36) {
                projects
                RecentBuilds()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 36) {
                ports
                AgentCommand()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, PanoramaLayout.margin)
        .padding(.top, 20)
        .confirmationDialog(
            LocalizedCopy.text("Stop this process?"),
            isPresented: Binding(get: { pendingPort != nil }, set: { if !$0 { pendingPort = nil } }), titleVisibility: .visible
        ) {
            Button(LocalizedCopy.text("Send stop signal"), role: .destructive) {
                if let pendingPort { model.terminateListeningPort(pendingPort) }
                pendingPort = nil
            }
            Button(LocalizedCopy.text("Keep running"), role: .cancel) { pendingPort = nil }
        } message: {
            Text(LocalizedCopy.text("MacFan sends SIGTERM only to a process you own, and only if its start time still matches."))
        }
    }

    private var projects: some View {
        let groups = Array(coder.projectEnergy.prefix(8)), top = groups.compactMap(\.watts).max() ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: LocalizedCopy.text("What is heating")) {
                if let watts = coder.systemWatts { Figure(Readout.decimal(watts), unit: LocalizedCopy.text("W, whole Mac")) }
            }
            if groups.isEmpty { Remark(LocalizedCopy.text("Measuring…")).frame(height: 32) }
            ForEach(groups) { group in
                ProjectLine(name: group.project, process: detail(group), watts: group.watts, top: top)
                    .accessibilityIdentifier("coder-project-\(group.project)")
            }
        }
    }

    private func detail(_ group: ProjectEnergyGroup) -> String {
        var parts = [group.processCount > 1 ? LocalizedCopy.format("%@ · %d processes", group.topProcess, group.processCount) : group.topProcess]
        if group.unmeasuredCount > 0 { parts.append(LocalizedCopy.format("%d not measured", group.unmeasuredCount)) }
        return parts.joined(separator: " · ")
    }

    private var ports: some View {
        let ports = coder.listeningPorts
        return VStack(alignment: .leading, spacing: 4) {
            SectionTitle(LocalizedCopy.text("Open ports"))
            if ports.isEmpty { Remark(LocalizedCopy.text("No local server is listening.")).frame(height: 32) }
            ForEach(ports.prefix(12)) { port in
                HStack(spacing: 12) {
                    Figure(String(port.port)).frame(width: 64, alignment: .leading)
                    Text(port.owner).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).layoutPriority(1)
                    if port.project != nil { Text(port.processName).font(.system(size: 12)).foregroundStyle(theme.label).lineLimit(1) }
                    Spacer(minLength: 4)
                    if port.opensInBrowser {
                        SmallButton(LocalizedCopy.text("Open")) { port.open() }
                            .accessibilityIdentifier("coder-port-open-\(port.port)")
                            .accessibilityLabel(LocalizedCopy.format("Open port %@ in the browser", String(port.port)))
                    }
                    SmallButton(LocalizedCopy.text("Stop")) { pendingPort = port }
                        .accessibilityIdentifier("coder-port-stop-\(port.port)")
                        .accessibilityLabel(LocalizedCopy.format("Stop %@ on port %@", port.processName, String(port.port)))
                }
                .frame(height: 32)
            }
        }
    }
}

/// The builds this Mac remembers, newest first.
private struct RecentBuilds: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    @State private var recorded: [BuildReplay] = []
    private static let limit = 8

    /// The one that is running is not in the history yet.
    private var recent: [BuildReplay] {
        let session = model.buildReplay.visibleBuilds, known = Set(session.map(\.startedAt))
        return Array((session + recorded.filter { !known.contains($0.startedAt) }).sorted { $0.startedAt > $1.startedAt }.prefix(Self.limit))
    }

    var body: some View {
        let recent = recent
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(LocalizedCopy.text("Recent builds"))
            if recent.isEmpty { Remark(LocalizedCopy.text("MacFan notices compilers by itself. The next build shows here.")) }
            ForEach(recent) { build in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(build.project ?? build.processNames.joined(separator: ", ")).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(line(build)).font(.system(size: 12)).monospacedDigit().foregroundStyle(theme.label).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let peak = build.peakCelsius { PastPeak(celsius: peak) }
                }
                .frame(height: 42)
                .accessibilityElement(children: .combine)
            }
        }
        .task(id: thermal.historyGeneration) {
            recorded = await model.builds(from: Date.now.addingTimeInterval(-30 * 86_400), to: .now)
        }
    }

    private func line(_ build: BuildReplay) -> String {
        var parts = [Readout.moment(build.startedAt)]
        parts.append(build.endedAt == nil ? LocalizedCopy.text("running") : Readout.duration(build.endedAt!.timeIntervalSince(build.startedAt), showsSeconds: true))
        if let energy = build.energyNanojoules, energy > 0 { parts.append("\(Readout.decimal(Double(energy) / 3.6e12, digits: 1)) Wh") }
        if build.slowedSeconds >= 1 { parts.append(LocalizedCopy.format("slowed for %@", Readout.duration(build.slowedSeconds, showsSeconds: true))) }
        return parts.joined(separator: " · ")
    }
}

/// How a coding agent reads this Mac. Absent when this copy of the app was
/// built without its command-line tool.
private struct AgentCommand: View {
    @Environment(\.pixelTheme) private var theme
    @State private var isCopied = false

    private var command: String? {
        let tool = Bundle.main.bundleURL.appendingPathComponent(AgentConnection.toolPath).path
        return FileManager.default.isExecutableFile(atPath: tool) ? AgentConnection.claudeCodeCommand(tool: tool) : nil
    }

    var body: some View {
        if let command {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(LocalizedCopy.text("Claude Code"))
                Remark(LocalizedCopy.text("Let your coding agent read temperature, power and throttling before it starts a heavy build. It can read, never change a fan."))
                HStack(spacing: 10) {
                    Text(verbatim: command)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SmallButton(LocalizedCopy.text(isCopied ? "Copied" : "Copy command"), isSelected: isCopied) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                        isCopied = true
                        MacFanHaptics.success()
                    }
                    .accessibilityIdentifier("coder-copy-agent-command")
                }
            }
            .task(id: isCopied) {
                guard isCopied else { return }
                try? await Task.sleep(for: .seconds(2))
                isCopied = false
            }
        }
    }
}
