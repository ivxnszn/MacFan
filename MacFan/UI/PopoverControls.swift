import SwiftUI

/// The large button: cool now, stop cooling, or set fan control up.
struct CoolButton: View {
    @Environment(AppModel.self) private var model
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var theme
    var height: CGFloat = 44
    let actions: PopoverActions

    var body: some View {
        if let until = control.coolBurstUntil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(until.timeIntervalSince(context.date)))
                button(
                    LocalizedCopy.format("Stop · %@ left", String(format: "%d:%02d", remaining / 60, remaining % 60)),
                    identifier: "popover-cool-burst-stop", isHeld: true, remaining: model.coolBurstFractionRemaining
                ) { model.stopCoolBurst() }
            }
        } else if control.capability.canAttemptControl {
            button(LocalizedCopy.text("Cool for 10 min"), identifier: "popover-cool-burst") { model.startCoolBurst() }
                .disabled(control.pendingMode != nil)
        } else if control.capability == .monitoring {
            button(control.capability.title, identifier: "popover-cool-burst") {}.disabled(true)
        } else {
            button(LocalizedCopy.text("Set up fan control"), identifier: "popover-set-up", action: actions.showSettings)
        }
    }

    private func button(
        _ title: String, identifier: String, isHeld: Bool = false, remaining: Double? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .overlay(alignment: .bottomLeading) {
                    if let remaining {
                        GeometryReader { proxy in
                            theme.onAction.opacity(0.45).frame(width: proxy.size.width * remaining, height: 4)
                        }
                        .frame(height: 4)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 5)
                    }
                }
        }
        .buttonStyle(PopoverButtonStyle(role: .primary, isHeld: isHeld))
        .accessibilityIdentifier(identifier)
    }
}

/// Auto, Smart, Max and Manual.
struct ModeButton: View {
    @Environment(AppModel.self) private var model
    @Environment(ControlLiveState.self) private var control
    let mode: FanMode
    var height: CGFloat = 34
    let actions: PopoverActions

    static let modes: [FanMode] = [.system, .smartBoost, .max, .expert]

    var body: some View {
        let needsUnlock = mode == .expert && !control.isExpertUnlocked
        let isLocked = mode != .system && !control.capability.canAttemptControl
        // A Cool Burst is Max with an end. The large button already says so.
        let isSelected = control.activeMode == mode && control.coolBurstUntil == nil
        let reason = [control.capability.detail, control.capability.howToFix].filter { !$0.isEmpty }.joined(separator: " ")
        let hint = needsUnlock ? LocalizedCopy.text("Manual is locked. Click it in the dashboard sidebar to unlock it.") : mode.subtitle
        Button(action: activate) {
            HStack(spacing: 5) {
                if isLocked || needsUnlock { PixelGlyph(.lock, pixel: 1) }
                Text(mode.uiTitle).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
        }
        .buttonStyle(PopoverButtonStyle(role: .mode(isSelected: isSelected)))
        .disabled(mode != .system && control.pendingMode != nil)
        .help(isLocked ? reason : hint)
        .accessibilityHint(isLocked ? control.capability.howToFix : hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("popover-mode-\(mode.rawValue)")
    }

    private func activate() {
        if mode == .expert, !control.isExpertUnlocked {
            actions.showDashboard(nil)
            model.activate(mode)
            return
        }
        if mode != .system, !control.capability.canControl { model.forceCapabilityRefresh() }
        model.activate(mode)
    }
}

/// Where to go from here.
struct PopoverFooter: View {
    @Environment(AppSettings.self) private var settings
    let actions: PopoverActions

    var body: some View {
        @Bindable var settings = settings
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            Button { actions.showDashboard(nil) } label: {
                Text(LocalizedCopy.text("Dashboard")).font(.system(size: 13, weight: .medium)).fixedSize().padding(.horizontal, 10).frame(height: 28)
            }
            .buttonStyle(PopoverButtonStyle(role: .quiet))
            .accessibilityIdentifier("popover-dashboard")
            Button(action: actions.showSettings) {
                PixelGlyph(.gear, pixel: 1.5).frame(width: 30, height: 28)
            }
            .buttonStyle(PopoverButtonStyle(role: .quiet))
            .accessibilityIdentifier("popover-settings")
            .accessibilityLabel(LocalizedCopy.text("Open MacFan settings"))
            Menu {
                Picker(LocalizedCopy.text("Style"), selection: $settings.style) {
                    ForEach(AppStyle.allCases) { style in Text(style.title).tag(style) }
                }
                Toggle(LocalizedCopy.text("Show fan details"), isOn: $settings.showPopoverFanBank)
                Divider()
                Button(LocalizedCopy.text("Quit MacFan"), action: actions.quit)
            } label: {
                PixelGlyph(.more, pixel: 1.5).frame(width: 30, height: 28)
            }
            .menuStyle(.button)
            .buttonStyle(PopoverButtonStyle(role: .quiet))
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityIdentifier("popover-more")
            .accessibilityLabel(LocalizedCopy.text("More MacFan actions"))
        }
        .frame(height: 28)
    }
}
