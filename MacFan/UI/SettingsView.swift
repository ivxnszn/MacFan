import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var thermal: ThermalLiveState
    @EnvironmentObject private var control: ControlLiveState
    private var model: AppModel { session.model }
    @EnvironmentObject private var settings: AppSettings
    @State private var showClearHistoryConfirmation = false
    @State private var showMissingInstallerAlert = false

    var body: some View {
        Form {
            section("General") {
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
            section("Fan control") {
                HStack(alignment: .top, spacing: 12) {
                    let tint: Color = control.capability.canControl ? .macFanMint : .macFanAmberLight
                    PixelGlyph(control.capability.pixelIcon, pixel: 1.5)
                        .foregroundStyle(tint)
                        .frame(width: 28, height: 28)
                        .background(tint.opacity(0.12), in: PixelRect(6))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(control.capability.title)
                            .macFanHeadline()
                            .foregroundStyle(Color.macFanPrimary)
                        ForEach([control.capability.detail, control.capability.howToFix].filter { !$0.isEmpty }, id: \.self) { sentence in
                            Text(sentence)
                                .macFanCallout()
                                .foregroundStyle(Color.macFanSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings-control-status")

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { capabilityActions }
                    VStack(alignment: .leading, spacing: 8) { capabilityActions }
                }
                .padding(.vertical, 2)
            }
            section("Menu bar") {
                Picker(LocalizedCopy.text("Menu bar shows"), selection: $settings.menuBarFormat) {
                    ForEach(MenuBarFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
            }
            section("Popover") {
                Toggle(LocalizedCopy.text("Show live fan speeds"), isOn: $settings.showPopoverFanBank)
                Toggle(LocalizedCopy.text("Show 90-minute heat curve"), isOn: $settings.showPopoverTimeline)
            }
            section("Dashboard") {
                Toggle(LocalizedCopy.text("Show fan response chart"), isOn: $settings.showDashboardRPMChart)
                Toggle(LocalizedCopy.text("Show inline insights"), isOn: $settings.showDashboardInlineInsights)
                Toggle(LocalizedCopy.text("Show supporting analytics"), isOn: $settings.showDashboardSupportingAnalytics)
                Text(LocalizedCopy.text("Choose how much supporting context appears on Now. Core temperature and cooling controls always remain visible."))
                    .macFanCaption()
                    .foregroundStyle(.secondary)
            }
            section("Alerts") {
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
            section("History") {
                LabeledContent(LocalizedCopy.text("Retention")) { Text(LocalizedCopy.text("Raw 24 h · 1-min 7 d · 5-min 30 d")) }
                LabeledContent(LocalizedCopy.text("Storage")) { Text(LocalizedCopy.text("Local SQLite — never leaves this Mac")) }
                MacFanSmallButton(LocalizedCopy.text("Clear local history")) { showClearHistoryConfirmation = true }
            }
            section("Safety") {
                Text(LocalizedCopy.text("Fan writes use MacFan’s restricted, root-owned local helper and stay off until an explicit hardware check succeeds. Quitting MacFan or losing its connection restores Auto."))
                    .macFanCaption()
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color.macFanCanvas)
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
            Text(LocalizedCopy.text("This copy of MacFan is incomplete. Download it again from github.com/ivxnszn/MacFan."))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Section {
            content()
        } header: {
            Text(LocalizedCopy.text(title)).macFanSectionLabel()
        }
    }

    @ViewBuilder
    private var capabilityActions: some View {
        MacFanSmallButton(control.capability.actionLabel) {
            showMissingInstallerAlert = !ControlSetupLauncher.openInstallerInTerminal(
                replacingCompetingController: control.capability == .externalController
            )
        }
        .accessibilityIdentifier("settings-install-helper")
        .help(LocalizedCopy.text("Opens the installer in Terminal. It installs the helper that changes fan speeds, and asks for your password once."))

        MacFanSmallButton(LocalizedCopy.text("Check again")) { model.forceCapabilityRefresh() }
            .accessibilityIdentifier("settings-check-status")
            .help(LocalizedCopy.text("Asks the helper again whether fan control was verified. This does not spin the fans."))
    }
}

/// The installer ships inside the app. It opens in Terminal instead of silently
/// escalating: Terminal shows the administrator prompt and the complete log.
enum ControlSetupLauncher {
    static func openInstallerInTerminal(replacingCompetingController: Bool = false) -> Bool {
        guard let installer = Bundle.main.url(forResource: "install-helper", withExtension: "sh", subdirectory: "Installer") else { return false }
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
}
