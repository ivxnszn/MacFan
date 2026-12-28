import SwiftUI

/// Everything that changes a fan, in one row that never leaves the window.
struct Dock: View {
    @Environment(\.pixelTheme) private var theme
    @Environment(AppModel.self) private var model
    let router: DashboardRouter
    /// Of the window.
    let width: CGFloat
    @State private var pointed: FanMode?

    var body: some View {
        let isPocket = theme.style == .pocket, isNarrow = width < 1_060, gap: CGFloat = isNarrow ? 16 : 28
        let inset: CGFloat = isPocket ? 18 : PanoramaLayout.margin
        VStack(spacing: 0) {
            if !isPocket { theme.track.frame(height: 3) }
            HStack(spacing: gap) {
                HStack(spacing: gap) {
                    CoolButton(height: 44, prefix: "dock", showSettings: SettingsOpener.show).frame(maxWidth: .infinity)
                    HStack(spacing: isPocket ? 8 : 2) {
                        ForEach(FanMode.dockOrder) { mode in
                            ModeButton(mode: mode, height: 44, prefix: "mode", pointed: $pointed) { choose(mode) }.frame(width: width < 1_160 ? 76 : 88)
                        }
                    }
                }
                // The speed of the fans stands under the second column of the pages.
                .frame(width: isNarrow ? 176 + gap + (isPocket ? 328 : 310) : width / 2 + PanoramaLayout.margin - gap - inset)
                FansLine(prefix: "dock", noteIdentifier: "control-status-title", pointed: pointed).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, inset)
            .frame(height: 72)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(LocalizedCopy.text("Fan control"))
    }

    /// Smart and Manual open what they can be told. A second press closes it.
    private func choose(_ mode: FanMode) {
        router.choose(mode, model: model)
    }
}

/// In place of the dock on a Mac that cools itself in silence.
struct FanlessLine: View {
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        Text(LocalizedCopy.text("This Mac has no fan. MacFan only reads it."))
            .font(.system(size: 13))
            .foregroundStyle(theme.label)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .padding(.horizontal, PanoramaLayout.margin)
            .accessibilityIdentifier("dock-fanless")
    }
}

extension DashboardRouter {
    func choose(_ mode: FanMode, model: AppModel) {
        let control = model.control
        if mode == .expert, !control.isExpertUnlocked {
            control.asksToUnlockManual = true
            return
        }
        let settings: DockPanel? = mode == .smartBoost ? .smart : mode == .expert ? .manual : nil
        if control.activeMode == mode, control.coolBurstUntil == nil, let settings {
            panel = panel == settings ? nil : settings
            return
        }
        model.press(mode)
        panel = control.capability.canAttemptControl ? settings : nil
    }
}

extension FanMode {
    static let dockOrder: [FanMode] = [.system, .smartBoost, .max, .expert]
}
