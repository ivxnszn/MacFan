import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @State private var showClearHistoryConfirmation = false
    @State private var showMissingInstallerAlert = false

    var body: some View {
        @Bindable var settings = settings
        let theme = PixelTheme.window(settings.style)
        Form {
            section("Style") { StylePicker() }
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
                    PixelGlyph(control.capability.pixelIcon, pixel: 1.5)
                        .foregroundStyle(theme.ink)
                        .frame(width: 28, height: 28)
                        .background(theme.raised, in: PixelRect(6))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(control.capability.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.ink)
                        ForEach([control.capability.detail, control.capability.howToFix].filter { !$0.isEmpty }, id: \.self) { sentence in
                            Text(sentence)
                                .font(.system(size: 13))
                                .foregroundStyle(theme.label)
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
            if control.capability.canAttemptControl {
                section("Smart") {
                    LabeledContent(LocalizedCopy.text("Smart steps in at")) {
                        Text(settings.temperatureUnit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius)).monospacedDigit()
                    }
                    Slider(value: Binding(get: { control.smartBoostPolicy.triggerCelsius }, set: { control.smartBoostPolicy = .nearest(to: $0) }), in: 60...95, step: 1)
                        .accessibilityLabel(LocalizedCopy.text("Temperature where Smart steps in"))
                        .accessibilityValue(settings.temperatureUnit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius))
                        .accessibilityIdentifier("settings-smart-threshold")
                }
            }
            section("Menu bar") {
                Picker(LocalizedCopy.text("Menu bar shows"), selection: $settings.menuBarFormat) {
                    ForEach(MenuBarFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
            }
            section("Alerts") {
                Toggle(LocalizedCopy.text("Notify on sustained high temperature"), isOn: $settings.alertsEnabled)
                if settings.alertsEnabled {
                    LabeledContent(LocalizedCopy.text("Threshold")) {
                        Text(settings.temperatureUnit.degreesWithUnit(settings.alertThresholdCelsius))
                            .monospacedDigit()
                    }
                    Slider(value: $settings.alertThresholdCelsius, in: 70...100, step: 1)
                        .accessibilityLabel(LocalizedCopy.text("Temperature that sends an alert"))
                        .accessibilityValue(settings.temperatureUnit.degreesWithUnit(settings.alertThresholdCelsius))
                    Text(LocalizedCopy.text("Fires after the CPU stays above the threshold for a minute, at most once every 15 minutes. Control-loss failures always notify."))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.label)
                }
            }
            section("History") {
                Text(LocalizedCopy.text("Everything stays on this Mac: every reading for a day, one a minute for a week, one every five minutes for a month."))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.label)
                SmallButton(LocalizedCopy.text("Clear local history")) { showClearHistoryConfirmation = true }
            }
            section("Safety") {
                Text(LocalizedCopy.text("Fan writes use MacFan’s restricted, root-owned local helper and stay off until an explicit hardware check succeeds. Quitting MacFan or losing its connection restores Auto."))
                    .font(.system(size: 12))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(theme.ground)
        .tint(theme.ink)
        .environment(\.pixelTheme, theme)
        .accessibilityIdentifier("settings-form")
        .frame(width: 500, height: 640)
        .confirmationDialog(LocalizedCopy.text("Clear all local history?"), isPresented: $showClearHistoryConfirmation, titleVisibility: .visible) {
            Button(LocalizedCopy.text("Clear history"), role: .destructive) { model.clearHistory() }
            Button(LocalizedCopy.text("Keep history"), role: .cancel) { }
        } message: {
            Text(LocalizedCopy.text("This permanently removes the temperatures, builds, slowdowns and project names kept on this Mac."))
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
            Text(LocalizedCopy.text(title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(PixelTheme.window(settings.style).label)
        }
    }

    @ViewBuilder
    private var capabilityActions: some View {
        SmallButton(control.capability.actionLabel) {
            showMissingInstallerAlert = !ControlSetupLauncher.openInstallerInTerminal(
                replacingCompetingController: control.capability == .externalController
            )
        }
        .accessibilityIdentifier("settings-install-helper")
        .help(LocalizedCopy.text("Opens the installer in Terminal. It installs the helper that changes fan speeds, and asks for your password once."))

        SmallButton(LocalizedCopy.text("Check again")) { model.forceCapabilityRefresh() }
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
