import SwiftUI

/// Where the figures and the trail stand in the picture, in points.
struct PanoramaLayout: Equatable {
    enum Size {
        /// Now, History, the pages that only keep a strip, and the menu bar.
        case full, medium, strip, popover
    }

    let style: AppStyle
    let size: Size
    let height: CGFloat
    /// Room for the tabs, which lie on the picture.
    var top: CGFloat = 0
    /// The most digits a figure needs here: two, or three above 99 degrees.
    var digits = 3
    /// A picture that reads now and nothing else. A click on it goes back to Now.
    var isStill = false

    /// The figures stand above the land, and not beside it.
    var hasSky: Bool { size == .full || size == .popover }

    static let margin: CGFloat = 24
    var inset: CGFloat { size == .popover ? 20 : Self.margin }

    /// The largest figures need room for a sky and a land around them.
    enum Scale { case grand, medium, small }
    var scale: Scale {
        switch size {
        case .full: height >= 340 ? .grand : .medium
        case .medium, .popover: .medium
        case .strip: .small
        }
    }

    /// One square of the picture.
    var pixel: CGFloat { style == .horizon ? 3 : 2 }

    /// The height of the figures, without the margins of their font.
    var figureHeight: CGFloat {
        switch scale {
        case .grand: style == .horizon ? 150 : style == .pocket ? 98 : 114
        case .medium: style == .horizon ? 75 : style == .pocket ? 63 : 76
        case .small: style == .pocket ? 35 : 38
        }
    }

    /// In whole pixels of the picture, so both share one grid.
    var figurePoints: CGFloat {
        switch scale {
        case .grand: style == .horizon ? 246 : style == .pocket ? 14 : 157.9
        case .medium: style == .horizon ? 123 : style == .pocket ? 9 : 105.3
        case .small: style == .horizon ? 61.5 : style == .pocket ? 5 : 52.6
        }
    }

    /// Room for "88°" or "188°". The screen of the pocket machine always has
    /// three places.
    var figureWidth: CGFloat {
        switch style {
        case .horizon: (figurePoints * (digits > 2 ? 1.61 : 1.29)).rounded(.up)
        case .paper, .lines: (figurePoints * (digits > 2 ? 2.05 : 1.6)).rounded(.up)
        case .pocket: (figurePoints * 18.1).rounded(.up)
        }
    }

    var figureTop: CGFloat { hasSky ? top + (scale == .grand ? 24 : size == .popover ? 18 : 20) : top + ((height - top - figureHeight) / 2).rounded() }

    /// Only the tall picture has a sky above its land. In the others the trail
    /// begins beside the figures.
    var leading: CGFloat { hasSky ? 0 : inset + figureWidth + 24 }

    func x(of column: Double, count: Int, width: CGFloat) -> CGFloat {
        leading + (width - leading) * CGFloat(column / Double(max(1, count)))
    }

    func column(at x: CGFloat, count: Int, width: CGFloat) -> Int? {
        guard count > 0, width > leading, x >= leading, x <= width else { return nil }
        return min(count - 1, Int((x - leading) / (width - leading) * CGFloat(count)))
    }
}

/// The large picture of the window: a stretch of time, how hot it was, and the
/// figure of now or of the moment under the pointer. A click keeps the moment.
struct Panorama: View {
    @Environment(ThermalLiveState.self) private var thermal
    let router: DashboardRouter
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    @State private var width: CGFloat = 0
    @FocusState private var isFocused: Bool

    private var panorama: PanoramaModel { router.panorama }
    private var isScrubbed: Bool { !layout.isStill }

    var body: some View {
        PanoramaPicture(live: router.systemSession, trail: trail, layout: layout) { point in
            guard isScrubbed else {
                router.selectedTab = .now
                return
            }
            isFocused = true
            panorama.pin(layout.column(at: point.x, count: trail.count, width: width), in: trail)
        }
        .onContinuousHover { phase in
            guard isScrubbed else { return }
            switch phase {
            case .active(let point): panorama.hover(layout.column(at: point.x, count: trail.count, width: width), in: trail)
            case .ended: panorama.hover(nil, in: trail)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .topLeading) { PanoramaVeil(panorama: panorama, trail: trail, layout: layout, width: width) }
        .overlay(alignment: .topLeading) {
            PanoramaFigure(panorama: panorama, layout: layout, identifier: layout.size == .popover ? "popover" : "dashboard")
                .padding(.leading, layout.inset)
                .padding(.top, layout.figureTop)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) { SalamanderCaption().padding(.top, layout.top + 12).padding(.trailing, PanoramaLayout.margin) }
        .overlay(alignment: .topLeading) { PanoramaCursor(panorama: panorama, trail: trail, layout: layout, width: width) }
        .frame(height: layout.height)
        .clipped()
        .focusable(isScrubbed)
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            guard isScrubbed else { return .ignored }
            panorama.step(press.key == .rightArrow ? 1 : -1, in: trail)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .help(isScrubbed ? "" : LocalizedCopy.text("Back to Now"))
    }
}

/// The picture alone, in the hand of the style.
struct PanoramaPicture: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    let live: SystemUsageViewModel?
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    var isBusy = false
    var onClick: ((CGPoint) -> Void)?
    @State private var celebratesUntil = Date.distantPast

    var body: some View {
        let pixel = layout.pixel, isFull = layout.hasSky
        Group {
            if layout.style == .horizon {
                PixelSceneView(
                    HorizonScene.self,
                    state: HorizonScene.State(
                        mood: thermal.mood, celsius: thermal.measuredCPUCelsius, ridge: trail.celsius, farRidge: trail.fans, wind: thermal.fanShare,
                        isBusy: isBusy || (live?.usage?.cpuTotalPercent ?? 0) > 30,
                        textColumns: Int((layout.inset + layout.figureWidth) / pixel) + 4,
                        textRows: isFull ? Int((layout.figureTop + layout.figureHeight) / pixel) + 3 : 0,
                        topRows: Int((layout.top / pixel).rounded(.up)) + 2, leading: Int(layout.leading / pixel),
                        celebrates: celebratesUntil > .now || Secrets.isElevenEleven(.now)
                    ),
                    pixel: pixel, onClick: onClick
                )
            } else {
                PixelSceneView(
                    TrailScene.self,
                    state: TrailScene.State(
                        style: layout.style, mood: thermal.mood, ridge: trail.celsius, farRidge: trail.fans,
                        textColumns: isFull ? Int(((layout.inset + layout.figureWidth + 16) / 8).rounded(.up) * 8 / pixel) : 0,
                        textRows: isFull ? Int((layout.figureTop + layout.figureHeight) / pixel) + 8 : 0,
                        topRows: Int(layout.top / pixel), leading: Int(layout.leading / pixel)
                    ),
                    pixel: pixel, onClick: onClick
                )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.height)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(LocalizedCopy.text("Temperature over time. The far ridge or the thin line is the speed of the fans."))
        .accessibilityValue(trail.spoken(settings.temperatureUnit))
        .accessibilityIdentifier(layout.size == .popover ? "popover-scene" : "panorama")
        .onReceive(NotificationCenter.default.publisher(for: .macFanSalamanderNoticed)) { _ in celebratesUntil = .now.addingTimeInterval(12) }
    }
}

/// The caption of a secret. It ends by itself.
struct SalamanderCaption: View {
    @Environment(\.pixelTheme) private var theme
    @State private var isShown = false

    var body: some View {
        ZStack {
            if isShown {
                let (face, points) = theme.figure(.row)
                Text(LocalizedCopy.text("The salamander noticed.")).font(face.font(points)).foregroundStyle(theme.ink).allowsHitTesting(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .macFanSalamanderNoticed)) { _ in isShown = true }
        .task(id: isShown) {
            guard isShown else { return }
            try? await Task.sleep(for: .seconds(12))
            isShown = false
        }
    }
}

/// How hot it is, or was.
private struct PanoramaFigure: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let panorama: PanoramaModel
    let layout: PanoramaLayout
    let identifier: String

    var body: some View {
        let celsius = panorama.cursor?.celsius ?? (panorama.day == nil ? thermal.measuredCPUCelsius : panorama.dayTrail?.peak?.celsius)
        TemperatureFigure(celsius: celsius, layout: layout, identifier: identifier)
    }
}

/// The temperature in the figures of the style, at one of three sizes.
struct TemperatureFigure: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let celsius: Double?
    let layout: PanoramaLayout
    let identifier: String

    var body: some View {
        switch layout.style {
        case .horizon:
            let side = layout.figurePoints / 41
            HeroTemperature(celsius: celsius, face: .jersey25, size: layout.figurePoints, identifier: identifier)
                // One pixel of the figure, towards the ground.
                .shadow(color: Color(hex: HorizonPalette.of(thermal.mood).sky[0]), radius: 0, x: side, y: side)
                .environment(\.pixelTheme, PixelTheme(style: theme.style, palette: inTheSky))
        case .paper, .lines:
            HeroTemperature(
                celsius: celsius, face: .geist, size: layout.figurePoints,
                tracking: layout.scale == .grand ? -6 : layout.scale == .small ? -2 : -4, tintsFigures: layout.style == .lines, identifier: identifier
            )
        case .pocket:
            DotMatrixTemperature(celsius: celsius, cell: layout.figurePoints, identifier: identifier)
        }
    }

    /// In the sky the degree sign is cream, like the figures.
    private var inTheSky: StylePalette {
        var palette = theme.palette
        palette.accent = palette.ink
        return palette
    }
}

/// What comes after the pointer is not yet known at that moment, so it fades.
/// A build under the pointer fades everything but itself.
private struct PanoramaVeil: View {
    @Environment(\.pixelTheme) private var theme
    let panorama: PanoramaModel
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let span = panorama.highlight, span.lowerBound <= trail.end, span.upperBound >= trail.start {
                let left = place(span.lowerBound), right = max(left + 6, place(span.upperBound))
                shade.frame(width: max(0, left - layout.leading)).offset(x: layout.leading)
                shade.frame(width: max(0, width - right)).offset(x: right)
            } else if let cursor = panorama.cursor {
                let x = place(cursor.date)
                shade.frame(width: max(0, width - x)).offset(x: x)
            }
        }
        .frame(width: max(0, width), height: layout.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shade: some View { theme.ground.opacity(0.42) }

    private func place(_ date: Date) -> CGFloat {
        let column = trail.columnLength > 0 ? date.timeIntervalSince(trail.start) / trail.columnLength : 0
        return layout.x(of: min(Double(trail.count), max(0, column)), count: trail.count, width: width)
    }
}

/// The line under the pointer, with its time.
private struct PanoramaCursor: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let panorama: PanoramaModel
    let trail: PanoramaTrail
    let layout: PanoramaLayout
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let cursor = panorama.cursor, let column = trail.column(at: cursor.date) {
                let x = layout.x(of: Double(column) + 0.5, count: trail.count, width: width), side = layout.pixel
                theme.ink.frame(width: side, height: layout.height - layout.top).offset(x: (x / side).rounded() * side, y: layout.top)
                Text(label(cursor))
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.ground)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(theme.ink)
                    // On the side with room for it.
                    .alignmentGuide(.leading) { size in x + size.width + 6 > width ? size.width - side : 0 }
                    .offset(x: (x / side).rounded() * side, y: layout.height - 30)
            }
        }
        .frame(width: max(0, width), height: layout.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: panorama.cursor == nil ? nil : panorama.asked) {
            guard let cursor = panorama.cursor else { return }
            let moment = await model.hottestMoment(from: cursor.span.lowerBound, to: cursor.span.upperBound)
            if !Task.isCancelled { panorama.show(moment) }
        }
    }

    /// The time, and how fast the fans turned then.
    private func label(_ cursor: PanoramaModel.Cursor) -> String {
        let time = trail.end.timeIntervalSince(trail.start) > 86_400 ? Readout.moment(cursor.date) : Readout.time(cursor.date)
        guard let share = cursor.fans, let maximum = thermal.snapshot.fans.map(\.maximumRPM).max() else { return time }
        let rpm = share * maximum
        return time + " · " + (rpm < 1 ? LocalizedCopy.text("fans stopped") : Readout.rpm(rpm))
    }
}

/// How the Mac is doing, or was at the moment under the pointer, and who asked
/// for it. The words stand on the ground, under the land.
struct VerdictWords: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(CoderLiveState.self) private var coder
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let panorama: PanoramaModel
    /// What to say while no moment is chosen. Nil speaks of now.
    var idle: MachineVerdict?
    let identifier: String

    var body: some View {
        let verdict = verdict, font = theme.figure(.title)
        VStack(alignment: .leading, spacing: 10) {
            Text(verdict.title)
                .font(font.face.font(font.size))
                .trimmedToCapitals(font.face, font.size)
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("\(identifier)-verdict")
            Text(verdict.reason)
                .font(.system(size: 15))
                .foregroundStyle(theme.label)
                .lineLimit(2)
                .accessibilityIdentifier("\(identifier)-reason")
        }
    }

    private var verdict: MachineVerdict {
        guard let cursor = panorama.cursor else { return idle ?? MachineVerdict(thermal: thermal, coder: coder, trend: TrendCopy(thermal: thermal, control: control, unit: settings.temperatureUnit)) }
        return MachineVerdict(past: cursor.celsius, moment: panorama.moment, wasSlowed: model.throttleJournal.isSlowed(during: cursor.span))
    }
}

/// The words, and on the other side the way back from a chosen moment.
struct VerdictRow<Trailing: View>: View {
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    var idle: MachineVerdict?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        let panorama = router.panorama
        HStack(alignment: .top, spacing: 24) {
            VerdictWords(panorama: panorama, idle: idle, identifier: "dashboard")
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                trailing
                if panorama.isPinned || panorama.day != nil {
                    SmallButton(LocalizedCopy.text("Back to live")) {
                        if panorama.day != nil { panorama.closeDay() } else { panorama.release() }
                    }
                    .accessibilityIdentifier("panorama-live")
                } else if panorama.cursor != nil {
                    Text(LocalizedCopy.text("Click to keep this moment")).font(.system(size: 13)).foregroundStyle(theme.label).fixedSize()
                }
            }
        }
        // Two lines of cause, so the page never moves under the pointer.
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
    }
}

extension VerdictRow where Trailing == EmptyView {
    init(router: DashboardRouter) {
        self.init(router: router) { EmptyView() }
    }
}

extension PanoramaTrail {
    /// The picture in one sentence.
    func spoken(_ unit: TemperatureUnit) -> String {
        let known = celsius.compactMap(\.self)
        guard let low = known.min(), let high = known.max() else { return LocalizedCopy.text("No samples yet") }
        return LocalizedCopy.format("from %@ to %@", unit.degreesWithUnit(low), unit.degreesWithUnit(high))
    }
}
