import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var thermal: ThermalLiveState
    @EnvironmentObject private var control: ControlLiveState
    @EnvironmentObject private var coder: CoderLiveState
    private var model: AppModel { session.model }
    @EnvironmentObject private var settings: AppSettings
    @State private var showClearHistoryConfirmation = false
    @State private var showMissingInstallerAlert = false

    var body: some View {
        Form {
            Section(LocalizedCopy.text("General")) {
                Toggle(LocalizedCopy.text("Launch MacFan at login"), isOn: $settings.launchAtLogin)
                    .accessibilityIdentifier("settings-launch-at-login")
                Picker(LocalizedCopy.text("Temperature unit"), selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .accessibilityIdentifier("settings-temperature-unit")
                Picker(LocalizedCopy.text("Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .accessibilityIdentifier("settings-language")
            }
            Section(LocalizedCopy.text("Fan control")) {
                // Prominent, scannable status with clear state, why, meaning, and fix.
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: control.capability.statusIcon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(control.capability.canControl ? Color.macFanMint : Color.macFanAmberLight)
                            .frame(width: 24, height: 24)
                            .background((control.capability.canControl ? Color.macFanMint : Color.macFanAmberLight).opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(control.capability.title)
                                    .macFanSubhead()
                                    .foregroundStyle(Color.macFanPrimary)
                                if !control.capability.canControl && !control.capability.monitorLabel.isEmpty {
                                    Text(control.capability.monitorLabel)
                                        .macFanCaption()
                                        .foregroundStyle(Color.macFanAmberLight)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.macFanAmberLight.opacity(0.15), in: Capsule())
                                }
                            }
                            Text(control.capability.shortReason)
                                .macFanCaption()
                                .foregroundStyle(Color.macFanSecondary)
                        }

                        Spacer()

                        if control.capability.canControl {
                            Label(LocalizedCopy.text("Full control"), systemImage: "checkmark.circle.fill")
                                .macFanCaption()
                                .foregroundStyle(Color.macFanMint)
                        } else {
                            Text(control.capability.monitorLabel.isEmpty ? LocalizedCopy.text("Monitoring only") : control.capability.monitorLabel)
                                .macFanCaption()
                                .foregroundStyle(Color.macFanAmberLight)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.macFanAmberLight.opacity(0.12), in: Capsule())
                                .overlay(Capsule().stroke(Color.macFanAmberLight.opacity(0.3), lineWidth: 0.5))
                        }
                    }
                    .help(LocalizedCopy.text("Current control capability. Ready means fan changes are verified. Not checked yet means Max, Smart, Manual, or Cool Burst can run the hardware check."))

                    // WHY
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedCopy.text("Why"))
                            .macFanSectionLabel()
                            .foregroundStyle(Color.macFanMuted)
                        Text(control.capability.whyMessage.isEmpty ? LocalizedCopy.text("Control is fully available.") : control.capability.whyMessage)
                            .macFanCallout()
                            .foregroundStyle(Color.macFanPrimary)
                    }

                    // WHAT IT MEANS
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedCopy.text("What this means"))
                            .macFanSectionLabel()
                            .foregroundStyle(Color.macFanMuted)
                        Text(control.capability.whatItMeans)
                            .macFanCallout()
                            .foregroundStyle(Color.macFanPrimary)
                    }

                    // HOW TO FIX (only when limited)
                    if control.capability.isMonitoringOnly {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedCopy.text("How to enable control"))
                                .macFanSectionLabel()
                                .foregroundStyle(Color.macFanMuted)
                            Text(control.capability.howToFix)
                                .macFanCallout()
                                .foregroundStyle(Color.macFanPrimary)
                        }
                    } else {
                        Text(LocalizedCopy.text("Helper verified. Fan tweaks (Smart, Max, Manual, Cool Burst) are enabled. Safety restore on quit or loss of connection."))
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                    }
                }
                .padding(.vertical, 4)
                .help(LocalizedCopy.text("Status explains the control state: whether fan control is verified, what is still limited, and the exact next step."))

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { capabilityActions }
                    VStack(alignment: .leading, spacing: 8) { capabilityActions }
                }
                .padding(.top, 6)
            }
            Section(LocalizedCopy.text("Menu bar")) {
                Picker(LocalizedCopy.text("Menu bar shows"), selection: $settings.menuBarFormat) {
                    ForEach(MenuBarFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
            }
            Section(LocalizedCopy.text("Popover")) {
                Toggle(LocalizedCopy.text("Show live fan speeds"), isOn: $settings.showPopoverFanBank)
                Toggle(LocalizedCopy.text("Show 90-minute heat curve"), isOn: $settings.showPopoverTimeline)
            }
            Section(LocalizedCopy.text("Dashboard")) {
                Toggle(LocalizedCopy.text("Show fan response chart"), isOn: $settings.showDashboardRPMChart)
                Toggle(LocalizedCopy.text("Show inline insights"), isOn: $settings.showDashboardInlineInsights)
                Toggle(LocalizedCopy.text("Show supporting analytics"), isOn: $settings.showDashboardSupportingAnalytics)
                Text(LocalizedCopy.text("Choose how much supporting context appears on Now. Core temperature and cooling controls always remain visible."))
                    .macFanCaption()
                    .foregroundStyle(.secondary)
            }
            Section(LocalizedCopy.text("Alerts")) {
                Toggle(LocalizedCopy.text("Notify on sustained high temperature"), isOn: $settings.alertsEnabled)
                if settings.alertsEnabled {
                    LabeledContent(LocalizedCopy.text("Threshold")) {
                        Text(settings.temperatureUnit.degreesWithUnit(settings.alertThresholdCelsius))
                            .monospacedDigit()
                    }
                    Slider(value: $settings.alertThresholdCelsius, in: 70...100, step: 1)
                    Text(LocalizedCopy.text("Fires after the CPU stays above the threshold for a minute, at most once every 15 minutes. Control-loss failures always notify."))
                        .macFanCaption()
                        .foregroundStyle(.secondary)
                }
            }
            Section(LocalizedCopy.text("History")) {
                LabeledContent(LocalizedCopy.text("Retention")) { Text(LocalizedCopy.text("Raw 24 h · 1-min 7 d · 5-min 30 d")) }
                LabeledContent(LocalizedCopy.text("Storage")) { Text(LocalizedCopy.text("Local SQLite — never leaves this Mac")) }
                Button(LocalizedCopy.text("Clear local history"), role: .destructive) { showClearHistoryConfirmation = true }
            }
            Section(LocalizedCopy.text("Safety")) {
                Text(LocalizedCopy.text("Fan writes use MacFan’s restricted, root-owned local helper and stay off until an explicit hardware check succeeds. Quitting MacFan or losing its connection restores Auto."))
                    .macFanCaption()
            }
        }
        .formStyle(.grouped)
        .accessibilityIdentifier("settings-form")
        .frame(width: 480, height: 560)
        .preferredColorScheme(.dark)
        .confirmationDialog(LocalizedCopy.text("Clear all local history?"), isPresented: $showClearHistoryConfirmation, titleVisibility: .visible) {
            Button(LocalizedCopy.text("Clear history"), role: .destructive) { model.clearHistory() }
            Button(LocalizedCopy.text("Keep history"), role: .cancel) { }
        } message: {
            Text(LocalizedCopy.text("This permanently removes MacFan’s local thermal samples and rollups."))
        }
        .alert(LocalizedCopy.text("MacFan installer not found"), isPresented: $showMissingInstallerAlert) {
            Button(LocalizedCopy.text("OK"), role: .cancel) { }
        } message: {
            Text(LocalizedCopy.text("Keep the MacFan source folder in ~/Documents/MacFan, then open Settings again. The expected installer is Scripts/install-local.sh."))
        }
    }

    @ViewBuilder
    private var capabilityActions: some View {
        Button {
            model.forceCapabilityRefresh()
        } label: {
            Label(LocalizedCopy.text("Check status now"), systemImage: "arrow.clockwise")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("settings-check-status")
        .help(LocalizedCopy.text("Re-reads whether the helper is installed and whether fan control has already been verified. This does not spin the fans."))

        Button {
            if !ControlSetupLauncher.openInstallerInTerminal(
                replacingCompetingController: control.capability == .externalController
            ) {
                showMissingInstallerAlert = true
            }
        } label: {
            Label(control.capability.actionLabel, systemImage: "wrench.and.screwdriver")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.borderedProminent)
        .tint(.macFanBlue)
        .accessibilityIdentifier("settings-install-helper")
        .help(LocalizedCopy.text("Opens Terminal with the local installer script. It builds and installs the narrow root helper that allows fan speed changes. Requires admin password once."))
    }
}

/// This product is private to this Mac, so setup deliberately opens the local,
/// reviewable installer instead of downloading code or silently escalating.
/// Terminal presents the administrator-password prompt and keeps the complete
/// install/repair log visible to the owner.
enum ControlSetupLauncher {
    static func openInstallerInTerminal(replacingCompetingController: Bool = false) -> Bool {
        guard let installer = installerURL else { return false }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: terminal.path) else { return false }
        let arguments = InstallerCommand.arguments(replacingCompetingController: replacingCompetingController)
        let command = (["/bin/zsh", installer.path] + arguments)
            .map(shellQuote)
            .joined(separator: " ")
        let launcher = FileManager.default.temporaryDirectory
            .appendingPathComponent("macfan-install-\(UUID().uuidString).command")
        let script = "#!/bin/zsh\n\(command)\n"
        do {
            try script.write(to: launcher, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        } catch {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([launcher], withApplicationAt: terminal, configuration: configuration)
        return true
    }

    private static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static var installerURL: URL? {
        let fileManager = FileManager.default
        var roots: [URL] = []
        if let override = ProcessInfo.processInfo.environment["MACFAN_SOURCE_ROOT"], !override.isEmpty {
            roots.append(URL(fileURLWithPath: override, isDirectory: true))
        }
        roots.append(URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true))
        roots.append(fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Documents/MacFan", isDirectory: true))
        return roots
            .map { $0.appendingPathComponent("Scripts/install-local.sh", isDirectory: false) }
            .first { fileManager.fileExists(atPath: $0.path) }
    }
}
