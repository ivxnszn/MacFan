import SwiftUI

/// The menu-bar surface answers one question at a glance: how is this Mac, and
/// why. The four styles arrange the same blocks. The evidence scrolls on a
/// small screen; the controls always stay in reach.
struct PopoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let actions: PopoverActions

    // Host load is sampled only while the popover is on screen: the .task
    // below is cancelled the moment it closes, so nothing polls in the menu bar.
    @State private var vitals: PopoverVitals?
    private let usageSampler = SystemUsageScheduler.shared

    static let width: CGFloat = 420

    /// Tall enough for three projects and both fans, and never taller than the
    /// screen.
    static func size(for style: AppStyle, hasFans: Bool) -> NSSize {
        let height: CGFloat = switch style {
        case .horizon: hasFans ? 720 : 576
        case .paper: hasFans ? 736 : 584
        case .pocket: hasFans ? 696 : 506
        case .lines: hasFans ? 740 : 584
        }
        return NSSize(width: width, height: min(height, (NSScreen.main?.visibleFrame.height ?? 760) - 32))
    }

    var body: some View {
        let style = settings.style, size = Self.size(for: style, hasFans: thermal.mayHaveFans)
        Group {
            switch style {
            case .horizon: HorizonPopover(vitals: vitals, actions: actions)
            case .paper: PaperPopover(vitals: vitals, actions: actions)
            case .pocket: PocketPopover(vitals: vitals, actions: actions)
            case .lines: LinesPopover(vitals: vitals, actions: actions)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .bottom) { toast }
        .environment(\.pixelTheme, PixelTheme(style: style, mood: thermal.mood))
        .task {
            // A real CPU delta (about 160 ms) instead of a first frame at 0%.
            vitals = PopoverVitals(await usageSampler.primedSample())
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                let next = PopoverVitals(await usageSampler.sample())
                if next != vitals { vitals = next }
            }
        }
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
                    // Above the buttons, whatever their height.
                    .padding(.bottom, settings.style == .pocket ? 214 : 170)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: control.toast)
    }
}

extension ThermalLiveState {
    /// False only once the sensors have answered and no fan did.
    var mayHaveFans: Bool { !snapshot.fans.isEmpty || snapshot.sensors.isEmpty }
}

/// The large button and the four modes, side by side with nothing else.
private struct ModeRow: View {
    var spacing: CGFloat = 4
    var height: CGFloat = 34
    let actions: PopoverActions

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(ModeButton.modes) { mode in ModeButton(mode: mode, height: height, actions: actions) }
        }
    }
}

/// The evidence. It only scrolls when the screen is too small for it. With
/// fewer projects than usual a spacer takes the room that is left, so the fans
/// stay beside the controls and nothing jumps.
private struct EvidenceScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView(showsIndicators: false) {
                content.frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: - Horizon

private struct HorizonPopover: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let vitals: PopoverVitals?
    let actions: PopoverActions

    var body: some View {
        VStack(spacing: 0) {
            EvidenceScroll {
                VStack(alignment: .leading, spacing: 0) {
                    HorizonHero(cpuPercent: vitals.map { Double($0.cpuPercent) }, identifier: "popover")
                    VStack(alignment: .leading, spacing: 0) {
                        TrendText().padding(.bottom, 12)
                        VitalsBlock(vitals: vitals, layout: .columns, actions: actions)
                            .padding(.bottom, 16)
                        HeatingBlock()
                        PortsBlock(actions: actions).padding(.top, 8)
                        Spacer(minLength: 16)
                        FansArea()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 8)
                }
            }
            VStack(spacing: 8) {
                if thermal.mayHaveFans {
                    CoolButton(actions: actions)
                    ModeRow(actions: actions)
                }
                PopoverFooter(actions: actions).padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(theme.ground)
    }
}

// MARK: - Paper

private struct PaperPopover: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let vitals: PopoverVitals?
    let actions: PopoverActions

    var body: some View {
        VStack(spacing: 0) {
            EvidenceScroll {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 20) {
                        PaperFigure(identifier: "popover")
                        HStack(alignment: .firstTextBaseline) {
                            HeroVerdict(font: .system(size: 20, weight: .semibold), identifier: "popover")
                            Spacer(minLength: 8)
                            TrendText()
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    DotField(rows: 9).padding(.top, 14)
                    VStack(alignment: .leading, spacing: 0) {
                        VitalsBlock(vitals: vitals, layout: .grid, actions: actions)
                        HeatingBlock(rowHeight: 26).padding(.top, 10)
                        PortsBlock(actions: actions).padding(.top, 6)
                        Spacer(minLength: 12)
                        FansArea()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                }
            }
            VStack(spacing: 8) {
                if thermal.mayHaveFans {
                    CoolButton(actions: actions)
                    ModeRow(actions: actions)
                }
                PopoverFooter(actions: actions).padding(.top, 2)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(theme.ground)
    }
}

/// The figure that fills the sheet. Three digits take one size less, in the
/// same room, so nothing below moves at 100°.
struct PaperFigure: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    let identifier: String

    var body: some View {
        let isLong = thermal.measuredCPUCelsius.map { settings.temperatureUnit.degrees($0).count > 3 } ?? false
        HeroTemperature(face: .geist, size: isLong ? 157.9 : 184.2, tracking: isLong ? -6 : -7, identifier: identifier)
            .frame(height: 133, alignment: .bottom)
    }
}

// MARK: - Pocket

private struct PocketPopover: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var screen
    let vitals: PopoverVitals?
    let actions: PopoverActions

    private static let machine = PixelTheme(style: .pocket, palette: .pocketCase)

    var body: some View {
        let machine = Self.machine
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: "MacFan")
                    .font(PixelFace.jersey10.font(28))
                    .trimmedToCapitals(.jersey10, 28)
                    .foregroundStyle(machine.label)
                Spacer(minLength: 8)
                if thermal.mayHaveFans { FanNote() }
                // The lamp of the machine. Lit while MacFan drives the fans.
                Rectangle()
                    .fill(control.activeMode == .system ? machine.track : machine.accent)
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
            .frame(height: 36)
            lcd
            if thermal.mayHaveFans { deck.padding(.top, 12) }
            PopoverFooter(actions: actions)
                .padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(machine.ground)
        .overlay { PocketBevel() }
        .environment(\.pixelTheme, machine)
    }

    private var lcd: some View {
        EvidenceScroll {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    HeroVerdict(font: .system(size: 16, weight: .semibold), identifier: "popover")
                    Spacer(minLength: 8)
                    TrendText()
                }
                HStack(alignment: .bottom, spacing: 0) {
                    DotMatrixTemperature(identifier: "popover")
                    Spacer(minLength: 0)
                    DotField(cell: 5, gap: 1, rows: 14, columns: 14, usesAccent: true)
                }
                .padding(.top, 12)
                screen.ink.frame(height: 3).padding(.vertical, 12)
                VitalsBlock(vitals: vitals, layout: .columns, actions: actions)
                screen.ink.frame(height: 3).padding(.top, 12).padding(.bottom, 6)
                HeatingBlock(rowHeight: 27)
                PortsBlock(actions: actions).padding(.top, 4)
                Spacer(minLength: 4)
                if settings.showPopoverFanBank { FansBlock(layout: .rows) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background { LiquidCrystal(ink: screen.ink).background(screen.ground) }
        .environment(\.pixelTheme, screen)
        .padding(6)
        .background(Self.machine.ink)
        .padding(3)
        .background(Self.machine.track)
    }

    private var deck: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 8) {
                PixelSceneView(FanScene.self, state: .init(speed: thermal.fanShare), pixel: 3)
                    .frame(width: 108, height: 108)
                    .clipShape(PixelRect(14))
                    .accessibilityHidden(true)
                FanGauge().frame(width: 108)
            }
            VStack(spacing: 8) {
                CoolButton(height: 42, actions: actions)
                Grid(horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow { key(.system); key(.smartBoost) }
                    GridRow { key(.max); key(.expert) }
                }
            }
        }
    }

    private func key(_ mode: FanMode) -> some View { ModeButton(mode: mode, height: 32, actions: actions) }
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

/// The fine grid of a liquid-crystal screen, drawn once.
private struct LiquidCrystal: View {
    let ink: Color

    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for x in stride(from: 0, to: size.width, by: 3) { grid.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height)) }
            for y in stride(from: 0, to: size.height, by: 3) { grid.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5)) }
            context.fill(grid, with: .color(ink.opacity(0.07)))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Lines

private struct LinesPopover: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let vitals: PopoverVitals?
    let actions: PopoverActions

    var body: some View {
        VStack(spacing: 0) {
            EvidenceScroll {
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        LinesHeader(identifier: "popover").padding(.top, 22).padding(.bottom, 12)
                        DotField(cell: 4, gap: 1, rows: 7, columns: 95, usesAccent: true).padding(.bottom, 4)
                        VitalsBlock(vitals: vitals, layout: .lines, actions: actions)
                        if settings.showPopoverFanBank { FansBlock(layout: .lines) }
                        // Each fan has its bar already. The gauge is here for its handle.
                        if control.letsOwnerSetSpeed, !thermal.snapshot.fans.isEmpty { FanGauge().padding(.top, 6) }
                        Text(LocalizedCopy.text("Who is heating"))
                            .font(.system(size: 14))
                            .foregroundStyle(theme.label)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 14)
                            .padding(.bottom, 6)
                    }
                    .padding(.horizontal, 20)
                    HeatingBlock(rowHeight: 32)
                    Spacer(minLength: 10)
                    PortsBlock(actions: actions).padding(.horizontal, 20).padding(.bottom, 14)
                }
            }
            if thermal.mayHaveFans {
                CoolButton(height: 46, actions: actions)
                ModeRow(spacing: 0, height: 38, actions: actions).background(theme.track)
            }
            HStack(spacing: 8) {
                if thermal.mayHaveFans { FanNote().layoutPriority(1) }
                PopoverFooter(actions: actions)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(theme.ground)
    }
}

/// The temperature in the accent, with the verdict and the trend beside it.
struct LinesHeader: View {
    let identifier: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            HeroTemperature(face: .geist, size: 92.1, tracking: -3, tintsFigures: true, identifier: identifier)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 5) {
                HeroVerdict(font: .system(size: 20, weight: .semibold), identifier: identifier)
                TrendText()
            }
        }
    }
}
