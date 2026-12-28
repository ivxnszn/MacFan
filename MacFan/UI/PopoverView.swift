import SwiftUI

/// The menu-bar surface answers one question at a glance, how is this Mac and
/// why, and puts the button that cools it right under the answer. It is the
/// window in one column: the same picture, the same words, the same controls.
struct PopoverView: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let actions: PopoverActions

    /// The moment under the pointer, and the load counters. Both live only while
    /// the popover is on screen, so nothing polls from the menu bar.
    @State private var router = DashboardRouter()

    private var showsFans: Bool { thermal.mayHaveFans || control.holdsFans }

    static let width: CGFloat = 400
    private static let picture: CGFloat = 180

    /// Tall enough for three projects, and never taller than the screen.
    static func size(for style: AppStyle, hasFans: Bool) -> NSSize {
        let height: CGFloat = style == .pocket ? (hasFans ? 692 : 522) : (hasFans ? 664 : 496)
        return NSSize(width: width, height: min(height, (NSScreen.main?.visibleFrame.height ?? 760) - 32))
    }

    var body: some View {
        let style = settings.style, size = Self.size(for: style, hasFans: showsFans)
        Group {
            if style == .pocket {
                PocketPopover(router: router, actions: actions, picture: Self.picture)
            } else {
                VStack(spacing: 0) {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            PopoverPicture(router: router, height: Self.picture)
                            VStack(alignment: .leading, spacing: 16) {
                                PopoverWords(router: router)
                                if showsFans { PopoverControls(actions: actions) }
                                HeatingBlock(panorama: router.panorama)
                                VitalsLine(router: router, actions: actions)
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    PopoverFooter(actions: actions).padding(.horizontal, 20).padding(.vertical, 14)
                }
                .background(PixelTheme(style: style, mood: thermal.mood).ground)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .bottom) { toast }
        .environment(\.pixelTheme, PixelTheme(style: style, mood: thermal.mood))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: thermal.mood)
        .task { await router.systemSession.run() }
    }

    private var toast: some View {
        ZStack {
            if let message = control.toast {
                let theme = PixelTheme(style: settings.style, mood: thermal.mood)
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.ground)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(theme.ink, in: PixelRect(6))
                    .padding(.horizontal, 24)
                    // Above the footer, clear of the buttons that caused it.
                    .padding(.bottom, 58)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: control.toast)
        .allowsHitTesting(false)
    }
}

extension ThermalLiveState {
    /// False only once the sensors have answered and no fan did.
    var mayHaveFans: Bool { !snapshot.fans.isEmpty || snapshot.sensors.isEmpty }
}

/// The same picture as the window, with its pointer and its clicks.
private struct PopoverPicture: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    let height: CGFloat

    var body: some View {
        let trail = thermal.trail
        Panorama(router: router, trail: trail, layout: PanoramaLayout(
            style: theme.style, size: .popover, height: height, digits: thermal.digits(in: trail, settings.temperatureUnit)
        ))
    }
}

private struct PopoverWords: View {
    let router: DashboardRouter

    var body: some View {
        VerdictWords(panorama: router.panorama, identifier: "popover")
            // Two lines of cause, whatever they say.
            .frame(maxWidth: .infinity, minHeight: 73, alignment: .topLeading)
    }
}

/// Cool, the four modes, and the fans.
private struct PopoverControls: View {
    @Environment(\.pixelTheme) private var theme
    let actions: PopoverActions
    @State private var pointed: FanMode?

    var body: some View {
        VStack(spacing: 14) {
            CoolButton(height: 44, showSettings: actions.showSettings)
            PopoverModes(actions: actions, pointed: $pointed)
            FansLine(prefix: "popover", noteIdentifier: "popover-control-status", pointed: pointed)
        }
    }
}

private struct PopoverModes: View {
    @Environment(AppModel.self) private var model
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var theme
    let actions: PopoverActions
    @Binding var pointed: FanMode?

    var body: some View {
        HStack(spacing: theme.style == .pocket ? 8 : 4) {
            ForEach(FanMode.dockOrder) { mode in
                ModeButton(mode: mode, height: 34, pointed: $pointed) {
                    guard mode == .expert, !control.isExpertUnlocked else {
                        model.press(mode)
                        return
                    }
                    // The question needs a window that stays open.
                    actions.showDashboard(nil)
                    control.asksToUnlockManual = true
                }
            }
        }
    }
}

// MARK: - Pocket

/// The machine in the hand: a screen, and its keys under the thumb.
private struct PocketPopover: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var screen
    let router: DashboardRouter
    let actions: PopoverActions
    let picture: CGFloat

    var body: some View {
        let machine = PixelTheme(style: .pocket, palette: .pocketCase)
        VStack(spacing: 14) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    PopoverPicture(router: router, height: picture - 12)
                    VStack(alignment: .leading, spacing: 14) {
                        PopoverWords(router: router)
                        HeatingBlock(panorama: router.panorama)
                        VitalsLine(router: router, actions: actions)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background { LiquidCrystal(ink: screen.ink).background(screen.ground) }
            .environment(\.pixelTheme, screen)
            .padding(6)
            .background(machine.ink)
            .padding(3)
            .background(machine.track)
            if thermal.mayHaveFans || control.holdsFans { PopoverControls(actions: actions) }
            PopoverFooter(actions: actions)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(machine.ground)
        .overlay { PocketBevel() }
        .environment(\.pixelTheme, machine)
    }
}

/// The edge of the case, lit from the top left.
private struct PocketBevel: View {
    var body: some View {
        let light = Color(hex: StylePalette.pocketCase.raised), shade = Color(hex: StylePalette.pocketCase.track)
        ZStack {
            VStack { light.frame(height: 6); Spacer(minLength: 0); shade.frame(height: 6) }
            HStack { light.frame(width: 6); Spacer(minLength: 0); shade.frame(width: 6) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
