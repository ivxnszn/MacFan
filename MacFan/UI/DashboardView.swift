import SwiftUI

/// The window: a picture that is the reading, one page, and the dock that
/// changes the fans. Each part reads its own live values, so a new reading
/// redraws the parts that show it and not the window.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var router: DashboardRouter

    private var showsFans: Bool { thermal.mayHaveFans || control.holdsFans }
    /// History is built from recorded samples, so it needs no live counters.
    private var needsLiveUsage: Bool { thermal.isDashboardVisible && router.selectedTab != .history }

    var body: some View {
        @Bindable var control = control
        let theme = PixelTheme(style: settings.style, mood: thermal.mood)
        GeometryReader { proxy in
            Group {
                if theme.style == .pocket {
                    PocketWindow(router: router, size: proxy.size)
                } else {
                    VStack(spacing: 0) {
                        DashboardScreen(router: router, height: proxy.size.height, tabs: TitleRow.height)
                            .overlay(alignment: .top) { TitleRow(router: router) }
                        if showsFans { Dock(router: router, width: proxy.size.width) } else { FanlessLine() }
                    }
                }
            }
            .overlay { if router.isPaletteOpen { CommandPalette(router: router) } }
        }
        .ignoresSafeArea()
        .background { (theme.style == .pocket ? Color(hex: StylePalette.pocketCase.ground) : theme.ground).ignoresSafeArea() }
        .environment(\.pixelTheme, theme)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: thermal.mood)
        .background {
            // Escape closes what is on top, wherever the focus is.
            Button("", action: router.goBack).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
        .task(id: needsLiveUsage) {
            guard needsLiveUsage else { return }
            await router.systemSession.run()
        }
        .confirmationDialog(LocalizedCopy.text("Unlock Manual controls?"), isPresented: $control.asksToUnlockManual, titleVisibility: .visible) {
            Button(LocalizedCopy.text("Unlock Manual"), role: .destructive) {
                model.unlockExpert()
                // It can still refuse, and then says why.
                if control.isExpertUnlocked { router.panel = .manual }
            }
            Button(LocalizedCopy.text("Keep protected"), role: .cancel) {}
        } message: {
            Text(LocalizedCopy.text("Manual controls can replace macOS fan behavior. MacFan still clamps every target to the fan’s discovered hardware limits and requires a maximum-RPM top point."))
        }
    }
}

/// The picture and the page under it.
struct DashboardScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    /// Of the whole window.
    let height: CGFloat
    /// The tabs that lie on the picture.
    let tabs: CGFloat

    private func layout(for trail: PanoramaTrail) -> PanoramaLayout {
        // Whole pixels in every style.
        func whole(_ value: CGFloat) -> CGFloat { (value / 6).rounded() * 6 }
        let style = settings.style, digits = thermal.digits(in: trail, settings.temperatureUnit)
        let strip = PanoramaLayout(style: style, size: .strip, height: tabs > 0 ? 108 : 66, top: tabs, digits: digits, isStill: true)
        return switch router.selectedTab {
        case .now:
            height < 640
                ? PanoramaLayout(style: style, size: .medium, height: whole(max(168, height * 0.3)), top: tabs, digits: digits)
                // The words and the numbers need the same height in every window.
                // The picture takes the rest.
                : PanoramaLayout(style: style, size: .full, height: whole(min(620, max(276, height - 404))), top: tabs, digits: digits)
        case .history:
            PanoramaLayout(style: style, size: .medium, height: whole(min(252, max(162, height * 0.28))), top: tabs, digits: digits)
        case .projects:
            height < 760 ? strip : PanoramaLayout(style: style, size: .medium, height: whole(min(300, height * 0.24)), top: tabs, digits: digits, isStill: true)
        case .mac: strip
        }
    }

    var body: some View {
        let trail = trail, layout = layout(for: trail)
        VStack(spacing: 0) {
            Panorama(router: router, trail: trail, layout: layout)
            page(trail, layout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { if theme.style == .pocket { LiquidCrystal(ink: theme.ink).background(theme.ground) } else { theme.ground } }
        .overlay(alignment: .bottomLeading) { DockPanelView(router: router) }
        // Above the panel: a refused command must not hide its reason under it.
        .overlay(alignment: .bottom) { DashboardToast().padding(.bottom, 14) }
    }

    private var trail: PanoramaTrail {
        guard router.selectedTab == .history else { return thermal.trail }
        return router.panorama.dayTrail ?? thermal.rangeTrail
    }

    private func page(_ trail: PanoramaTrail, _ layout: PanoramaLayout) -> some View {
        ScrollView(showsIndicators: false) {
            Group {
                switch router.selectedTab {
                case .now: NowPage(router: router)
                case .history: HistoryPage(router: router, trail: trail, layout: layout)
                case .projects: ProjectsPage()
                case .mac: MacPage(router: router)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { PageEnd(ground: theme.ground) }
        .accessibilityIdentifier("dashboard-page")
        // A new page starts at its top, and the hidden one is really gone:
        // nothing keeps redrawing it on every reading.
        .id(router.selectedTab)
    }
}

/// Lines that go on under the dock dissolve instead of being cut. The page ends
/// with more empty room than this is tall, so its last line is always whole.
private struct PageEnd: View {
    let ground: Color
    private static let pixel: CGFloat = 3

    var body: some View {
        Image(size: CGSize(width: 24, height: 12), opaque: false) { context in
            var dots = Path()
            for row in 0..<4 {
                for column in 0..<8 where row == 3 || PixelDither.thresholds[row * 2 * 8 + column] < Float(row + 1) / 4 {
                    dots.addRect(CGRect(x: CGFloat(column) * Self.pixel, y: CGFloat(row) * Self.pixel, width: Self.pixel, height: Self.pixel))
                }
            }
            context.fill(dots, with: .color(ground))
        }
        .resizable(resizingMode: .tile)
        .frame(height: 12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The tabs, on the sky. They leave room for the three window buttons.
struct TitleRow: View {
    static let height: CGFloat = 36

    @Environment(\.pixelTheme) private var theme
    @Bindable var router: DashboardRouter

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(DashboardTab.allCases.enumerated()), id: \.element) { index, tab in
                UnderlinedChoice(title: tab.title, isSelected: router.selectedTab == tab, height: Self.height) {
                    router.selectedTab = tab
                    MacFanHaptics.tick()
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .help("⌘\(index + 1)")
                .accessibilityIdentifier("dashboard-tab-\(tab.rawValue)")
            }
            Spacer(minLength: 12)
            Button { router.isPaletteOpen.toggle() } label: {
                HStack(spacing: 8) {
                    Text(LocalizedCopy.text("Search")).font(.system(size: 13, weight: .medium))
                    Text(verbatim: "⌘K").font(.system(size: 12, weight: .medium)).opacity(0.72)
                }
                .padding(.horizontal, 10)
                .frame(height: 24)
            }
            .buttonStyle(PixelButtonStyle())
            .keyboardShortcut("k", modifiers: .command)
            .accessibilityIdentifier("dashboard-search")
            Button(action: SettingsOpener.show) { PixelGlyph(.gear, pixel: 1.5).frame(width: 28, height: 24) }
                .buttonStyle(PixelButtonStyle())
                .help(LocalizedCopy.text("Open MacFan settings"))
                .accessibilityLabel(LocalizedCopy.text("Open MacFan settings"))
                .accessibilityIdentifier("dashboard-settings")
                .padding(.leading, 4)
        }
        .environment(\.pixelTheme, onTheSky)
        .padding(.leading, 82)
        .padding(.trailing, theme.style == .pocket ? 12 : PanoramaLayout.margin)
        .frame(height: Self.height)
    }

    /// The sky is lighter than the ground, so quiet words need the full cream.
    private var onTheSky: PixelTheme {
        guard theme.style == .horizon else { return theme }
        var palette = theme.palette
        palette.label = StylePalette.mix(palette.ink, into: palette.ground, 0.9)
        return PixelTheme(style: theme.style, palette: palette)
    }
}

// MARK: - Pocket

/// The machine at full size: its case, its screen, and its keys.
private struct PocketWindow: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var screen
    let router: DashboardRouter
    let size: CGSize

    var body: some View {
        let machine = PixelTheme(style: .pocket, palette: .pocketCase), showsFans = thermal.mayHaveFans || control.holdsFans
        VStack(spacing: 0) {
            TitleRow(router: router).environment(\.pixelTheme, machine)
            DashboardScreen(router: router, height: size.height - 60, tabs: 0)
                .environment(\.pixelTheme, screen)
                .clipped()
                .padding(6)
                .background(machine.ink)
                .padding(3)
                .background(machine.track)
                .padding(.horizontal, 12)
                .padding(.top, 4)
            if showsFans {
                Dock(router: router, width: size.width).environment(\.pixelTheme, machine)
            } else {
                FanlessLine().environment(\.pixelTheme, machine)
            }
        }
        .background(machine.ground)
    }
}

/// The fine grid of a liquid-crystal screen, drawn once.
struct LiquidCrystal: View {
    let ink: Color

    var body: some View {
        // One small tile, repeated: a whole window would be a large bitmap.
        Image(size: CGSize(width: 48, height: 48), opaque: false) { context in
            var grid = Path()
            for step in stride(from: CGFloat(0), to: 48, by: 3) {
                grid.addRect(CGRect(x: step, y: 0, width: 0.5, height: 48))
                grid.addRect(CGRect(x: 0, y: step, width: 48, height: 0.5))
            }
            context.fill(grid, with: .color(ink.opacity(0.07)))
        }
        .resizable(resizingMode: .tile)
        .accessibilityHidden(true)
    }
}

/// What has just happened, above the dock.
private struct DashboardToast: View {
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = control.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.ground)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(theme.ink, in: PixelRect(6))
                    .padding(.horizontal, 24)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: control.toast)
        .allowsHitTesting(false)
    }
}
