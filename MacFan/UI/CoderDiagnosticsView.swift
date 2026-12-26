import AppKit
import SwiftUI

struct CoderDiagnosticsView: View {
    let journal: ThrottleJournal
    let builds: BuildReplayDetector
    @Environment(AppModel.self) private var model
    @Environment(CoderLiveState.self) private var coder
    @State private var pendingPort: ListeningPort?
    @State private var copiedConnection = false

    private var groups: [ProjectEnergyGroup] { coder.projectEnergy }
    private var ports: [ListeningPort] { coder.listeningPorts }

    /// Nil when this copy of the app was built without its command-line tool.
    private var connectionCommand: String? {
        let tool = Bundle.main.bundleURL.appendingPathComponent(AgentConnection.toolPath).path
        guard FileManager.default.isExecutableFile(atPath: tool) else { return nil }
        return AgentConnection.claudeCodeCommand(tool: tool)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
            HStack {
                Text(LocalizedCopy.text("Coder diagnostics")).macFanTitle2().foregroundStyle(Color.macFanPrimary)
                Spacer()
                MacFanSmallButton(LocalizedCopy.text("Name this Mac’s sensors"), action: addMac)
                    .accessibilityIdentifier("coder-add-mac")
                    .help(LocalizedCopy.text("Copies the list of this Mac’s sensors, without any personal data, and opens MacFan’s page on GitHub. Nothing is sent until you do it."))
            }
            Text(journal.summary)
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
                .accessibilityIdentifier("coder-throttle-summary")

            HStack(spacing: 12) {
                metric(LocalizedCopy.text("System power"), coder.systemWatts.map { Readout.watts($0) } ?? LocalizedCopy.text("Unavailable"))
                metric(LocalizedCopy.text("Projects"), "\(groups.count)")
                metric(LocalizedCopy.text("Listening ports"), "\(ports.count)")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedCopy.text("Who is heating")).macFanSectionLabel()
                if groups.isEmpty {
                    Text(LocalizedCopy.text("No process energy samples yet.")).macFanCallout().foregroundStyle(Color.macFanSecondary)
                } else {
                    ForEach(groups.prefix(8)) { group in
                        HStack(spacing: 10) {
                            Text(group.project).macFanSubhead().foregroundStyle(Color.macFanPrimary).lineLimit(1)
                            Text(processText(group)).macFanCaption().foregroundStyle(Color.macFanMuted).lineLimit(1)
                            Spacer(minLength: 8)
                            PixelBar(fraction: (group.watts ?? 0) / max(groups.compactMap(\.watts).max() ?? 1, 0.1), tint: .macFanCyan)
                                .frame(width: 120)
                            Text(group.watts.map { LocalizedCopy.format("%.1f W", $0) } ?? "—")
                                .macFanSubhead()
                                .monospacedDigit()
                                .foregroundStyle(Color.macFanPrimary)
                                .frame(width: 58, alignment: .trailing)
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
                            Text(verbatim: "\(port.port)").macFanNumber(13, weight: .semibold).foregroundStyle(Color.macFanPrimary)
                            Text(port.processName).macFanCallout().foregroundStyle(Color.macFanSecondary)
                            if let project = port.project {
                                Text(project).macFanCaption().foregroundStyle(Color.macFanMuted)
                            }
                            Spacer()
                            if port.opensInBrowser {
                                MacFanSmallButton(LocalizedCopy.text("Open")) { open(port) }
                                    .accessibilityIdentifier("coder-port-open-\(port.port)")
                                    .accessibilityLabel(LocalizedCopy.format("Open port %@ in the browser", String(port.port)))
                            }
                            MacFanSmallButton(LocalizedCopy.text("Stop")) { pendingPort = port }
                                .accessibilityIdentifier("coder-port-stop-\(port.port)")
                                .accessibilityLabel(LocalizedCopy.format("Stop %@ on port %@", port.processName, String(port.port)))
                        }
                    }
                }
            }
            .macFanCard(padding: 14, radius: 14)

            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedCopy.text("Recent builds")).macFanSectionLabel()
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .macFanCard(padding: 14, radius: 14)

            if let connectionCommand { agentCard(connectionCommand) }
        }
        .confirmationDialog(
            LocalizedCopy.text("Stop this process?"),
            isPresented: Binding(get: { pendingPort != nil }, set: { if !$0 { pendingPort = nil } }),
            titleVisibility: .visible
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

    /// Copies this Mac's profile and opens the page where it is proposed to MacFan.
    private func addMac() {
        Task {
            let profile = await model.hardwareProfile()
            guard MacHardwareProfile.validate(profile), !profile.sensors.isEmpty,
                  let text = profile.json.flatMap({ String(data: $0, encoding: .utf8) }),
                  let page = profile.contributionURL(alreadyNamed: MacHardwareProfile.ofThisMac != nil) else {
                model.presentToast(LocalizedCopy.text("This Mac has no readable sensor to name"))
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            model.presentToast(LocalizedCopy.text("Copied. Paste it on the GitHub page"))
            NSWorkspace.shared.open(page)
        }
    }

    private func agentCard(_ command: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedCopy.text("Claude Code")).macFanSectionLabel()
            Text(LocalizedCopy.text("Let your coding agent read temperature, power and throttling before it starts a heavy build. It can read, never change a fan."))
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(verbatim: command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.macFanPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                MacFanSmallButton(LocalizedCopy.text(copiedConnection ? "Copied" : "Copy command"), isSelected: copiedConnection) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                    copiedConnection = true
                    MacFanHaptics.success()
                }
                .accessibilityIdentifier("coder-copy-agent-command")
            }
        }
        .macFanCard(padding: 14, radius: 14)
        .task(id: copiedConnection) {
            guard copiedConnection else { return }
            try? await Task.sleep(for: .seconds(2))
            copiedConnection = false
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

    private func processText(_ group: ProjectEnergyGroup) -> String {
        var parts = [LocalizedCopy.format("%@ · %d processes", group.topProcess, group.processCount)]
        if group.unmeasuredCount > 0 { parts.append(LocalizedCopy.format("%d not measured", group.unmeasuredCount)) }
        return parts.joined(separator: " · ")
    }

    private func buildLine(_ build: BuildReplay) -> String {
        let duration = Readout.duration((build.endedAt ?? .now).timeIntervalSince(build.startedAt), showsSeconds: true)
        let peak = build.peakCelsius.map { TemperatureUnit.current.degreesWithUnit($0) } ?? "—"
        return Readout.time(build.startedAt) + " · " + LocalizedCopy.format("%@ · %@ · peak %@", build.processNames.joined(separator: ", "), duration, peak)
    }

    private func open(_ port: ListeningPort) {
        guard let url = URL(string: "http://localhost:\(port.port)") else { return }
        NSWorkspace.shared.open(url)
    }
}
