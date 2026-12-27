import SwiftUI

/// The CPU temperature in the figures of a style.
struct HeroTemperature: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let face: PixelFace
    let size: CGFloat
    var tracking: CGFloat = 0
    /// Colours the figures instead of the degree sign.
    var tintsFigures = false
    let identifier: String

    var body: some View {
        let reading = thermal.measuredCPUCelsius.map { settings.temperatureUnit.degrees($0).filter { $0 != "°" } }
        (Text(verbatim: reading ?? "—").foregroundStyle(tintsFigures ? theme.accent : theme.ink)
            + Text(verbatim: reading == nil ? "" : "°").foregroundStyle(theme.accent))
            .font(face.font(size))
            .kerning(tracking)
            .lineLimit(1)
            .fixedSize()
            .trimmedToCapitals(face, size)
            .accessibilityLabel(LocalizedCopy.text("CPU temperature"))
            .accessibilityValue(thermal.measuredCPUCelsius.map(settings.temperatureUnit.degreesWithUnit) ?? LocalizedCopy.text("No reading"))
            .accessibilityIdentifier("\(identifier)-temperature")
    }
}

extension MachineVerdict {
    @MainActor
    init(thermal: ThermalLiveState, coder: CoderLiveState) {
        self.init(
            mood: thermal.mood,
            thermalPressure: thermal.isUnderPressure,
            averageFanRPM: thermal.snapshot.averageActualRPM,
            hasFans: !thermal.snapshot.fans.isEmpty,
            heating: ProjectEnergyGrouping.heating(coder.projectEnergy, limit: 1).first,
            systemWatts: coder.systemWatts
        )
    }
}

/// How the Mac is doing, in a few words. The reason is one hover away.
struct HeroVerdict: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let font: Font
    let identifier: String

    var body: some View {
        let verdict = MachineVerdict(thermal: thermal, coder: coder)
        Text(verdict.title)
            .font(font)
            .foregroundStyle(theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            // Smaller when the row is short of width, never of height.
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            .help(verdict.reason)
            .accessibilityIdentifier("\(identifier)-verdict")
            .accessibilityHint(verdict.reason)
    }
}

/// The landscape, with the temperature and the verdict in its sky.
struct HorizonHero: View {
    static let pixel: CGFloat = 3

    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    /// Nil until the processor has been read twice.
    let cpuPercent: Double?
    let identifier: String
    /// Height, in pixels of the picture.
    var rows = 88
    /// For the dashboard: smaller figures, and more sky beside them.
    var isWide = false
    @State private var celebratesUntil = Date.distantPast

    var body: some View {
        let columns = thermal.temperatureColumns(120)
        PixelSceneView(
            HorizonScene.self,
            state: HorizonScene.State(
                mood: thermal.mood,
                celsius: thermal.measuredCPUCelsius,
                ridge: columns,
                farRidge: thermal.fanColumns(120),
                wind: thermal.fanShare,
                isBusy: (cpuPercent ?? 0) > 30,
                textColumns: 84,
                textRows: isWide ? 43 : 48,
                celebrates: celebratesUntil > .now || Secrets.isElevenEleven(.now)
            ),
            pixel: Self.pixel
        )
        .inspectsTrail(columns, date: { thermal.date(ofColumn: $0, in: columns.count) }, unit: settings.temperatureUnit)
        .frame(maxWidth: .infinity)
        .frame(height: CGFloat(rows) * Self.pixel)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(LocalizedCopy.text("Landscape. The sun stands as high as the processor is hot, the ridge is the temperature of the last 90 minutes."))
        .accessibilityValue(DotField.spoken(columns, unit: settings.temperatureUnit))
        .accessibilityIdentifier("\(identifier)-scene")
        .overlay(alignment: .topLeading) { figures }
        .overlay(alignment: .topTrailing) {
            if celebratesUntil > .now {
                Text(LocalizedCopy.text("The salamander noticed."))
                    .font(.pixel(19))
                    .foregroundStyle(theme.ink)
                    .padding(12)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .macFanSalamanderNoticed)) { _ in
            celebratesUntil = .now.addingTimeInterval(12)
        }
        .task(id: celebratesUntil) {
            // Ends the caption even if no reading arrives in the meantime.
            let remaining = celebratesUntil.timeIntervalSinceNow
            guard remaining > 0 else { return }
            try? await Task.sleep(for: .seconds(remaining))
            if !Task.isCancelled { celebratesUntil = .distantPast }
        }
    }

    private var figures: some View {
        let shade = Color(hex: HorizonPalette.of(thermal.mood).sky[0])
        return VStack(alignment: .leading, spacing: 16) {
            HeroTemperature(face: .jersey25, size: isWide ? 102 : 123, identifier: identifier)
                // One pixel of the picture, towards the ground.
                .shadow(color: shade, radius: 0, x: Self.pixel, y: Self.pixel)
                .allowsHitTesting(false)
            // Under the pointer, it tells its reason.
            HeroVerdict(font: PixelFace.jersey25.font(41), identifier: identifier)
                .trimmedToCapitals(.jersey25, 41)
                .shadow(color: shade, radius: 0, x: 1.5, y: 1.5)
        }
        .environment(\.pixelTheme, PixelTheme(style: theme.style, palette: Self.inTheSky(theme.palette)))
        .padding(.leading, 24)
        .padding(.top, 20)
    }

    /// In the sky the degree sign is cream, like the figures.
    private static func inTheSky(_ palette: StylePalette) -> StylePalette {
        var palette = palette
        palette.accent = palette.ink
        return palette
    }
}

/// The trail as a field of dots. A dot is seven degrees high, and the hot part
/// carries the colour.
struct DotField: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    var cell: CGFloat = 7
    var gap: CGFloat = 1.5
    var rows = 11
    var columns = 60
    /// Every column in the accent, for a style without a second ink.
    var usesAccent = false
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let values = thermal.temperatureColumns(columns)
        DotFieldDrawing(
            values: values, rows: rows, cell: cell, gap: gap,
            ink: usesAccent ? theme.accent : theme.ink, hot: theme.accent, empty: theme.track, progress: progress
        )
        .frame(width: CGFloat(columns) * cell, height: CGFloat(rows) * cell)
        .inspectsTrail(values, date: { thermal.date(ofColumn: $0, in: values.count) }, unit: settings.temperatureUnit)
        .onAppear {
            guard !reduceMotion, !UITestScenario.keepsStill else {
                progress = 1
                return
            }
            withAnimation(.easeOut(duration: 0.45)) { progress = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LocalizedCopy.text("Temperature of the last 90 minutes"))
        .accessibilityValue(Self.spoken(values, unit: settings.temperatureUnit))
    }

    static func spoken(_ values: [Double?], unit: TemperatureUnit) -> String {
        let known = values.compactMap(\.self)
        guard let low = known.min(), let high = known.max() else { return LocalizedCopy.text("No samples yet") }
        return LocalizedCopy.format("from %@ to %@", unit.degreesWithUnit(low), unit.degreesWithUnit(high))
    }
}

private struct DotFieldDrawing: View, Animatable {
    let values: [Double?]
    let rows: Int
    let cell: CGFloat
    let gap: CGFloat
    let ink: Color
    let hot: Color
    let empty: Color
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            var filled = Path(), warm = Path(), rest = Path()
            for (column, value) in values.enumerated() {
                let share = value.map { min(1, max(0, ($0 - HorizonScene.coldest) / (HorizonScene.hottest - HorizonScene.coldest))) }
                let height = share.map { max(1, Int(($0 * Double(rows) * progress).rounded())) } ?? 0
                let isHot = (value ?? 0) >= 82 || (column == values.count - 1 && value != nil)
                for row in 0..<rows {
                    let dot = CGRect(
                        x: CGFloat(column) * cell + gap / 2, y: CGFloat(rows - 1 - row) * cell + gap / 2,
                        width: cell - gap, height: cell - gap
                    )
                    if row >= height { rest.addRect(dot) } else if isHot { warm.addRect(dot) } else { filled.addRect(dot) }
                }
            }
            context.fill(rest, with: .color(empty))
            context.fill(filled, with: .color(ink))
            context.fill(warm, with: .color(hot))
        }
    }
}

/// The figures of a liquid-crystal screen. The dots that are off still show.
struct DotMatrixTemperature: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    var cell: CGFloat = 14
    let identifier: String

    private static let places = 3

    var body: some View {
        let reading = thermal.measuredCPUCelsius.map { settings.temperatureUnit.degrees($0) } ?? "—"
        let figures = DotDigits.places(reading, count: Self.places)
        let ink = theme.ink, cell = cell, step = CGFloat(DotDigits.columns) + 0.5
        Canvas { context, _ in
            var on = Path(), off = Path()
            for (place, rows) in figures.enumerated() {
                for row in 0..<DotDigits.rows {
                    let line = rows.map { Array($0[row]) }
                    for column in 0..<DotDigits.columns {
                        let dot = CGRect(
                            x: (CGFloat(place) * step + CGFloat(column)) * cell, y: CGFloat(row) * cell,
                            width: cell - 1, height: cell - 1
                        )
                        if line?[column] == "#" { on.addRect(dot) } else { off.addRect(dot) }
                    }
                }
            }
            // The degree sign, a ring of dots of half the size.
            if reading != "—" {
                let left = CGFloat(Self.places) * step * cell + 2, half = cell / 2
                for (x, y) in [(0.0, 0.0), (1, 0), (2, 0), (0, 1), (2, 1), (0, 2), (1, 2), (2, 2)] {
                    on.addRect(CGRect(x: left + x * half, y: y * half, width: half - 0.5, height: half - 0.5))
                }
            }
            context.fill(off, with: .color(ink.opacity(0.07)))
            context.fill(on, with: .color(ink))
        }
        .frame(width: CGFloat(Self.places) * step * cell + 2 + cell * 1.5, height: CGFloat(DotDigits.rows) * cell)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(LocalizedCopy.text("CPU temperature"))
        .accessibilityValue(thermal.measuredCPUCelsius.map(settings.temperatureUnit.degreesWithUnit) ?? LocalizedCopy.text("No reading"))
        .accessibilityIdentifier("\(identifier)-temperature")
    }
}

/// The head of the dashboard: the temperature, the verdict and its reason, with
/// the last 90 minutes. The same picture as the popover, with more room.
struct DashboardHero: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    let live: SystemUsageViewModel

    var body: some View {
        let style = settings.style, theme = PixelTheme(style: style, mood: thermal.mood)
        Group {
            switch style {
            case .horizon:
                VStack(spacing: 0) {
                    HorizonHero(cpuPercent: live.usage?.cpuTotalPercent, identifier: "dashboard", rows: 72, isWide: true)
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        HeroReason(identifier: "dashboard")
                        Spacer(minLength: 0)
                        TrendText()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
                    .padding(.bottom, 14)
                }
                .background(theme.ground)
            case .paper:
                sheet(theme) { PaperFigure(identifier: "dashboard") }
            case .pocket:
                sheet(theme) { DotMatrixTemperature(cell: 14, identifier: "dashboard") }
            case .lines:
                sheet(theme) { HeroTemperature(face: .geist, size: 131.6, tracking: -5, tintsFigures: true, identifier: "dashboard") }
            }
        }
        .clipShape(PixelRect(MacFanMetrics.radiusL))
        .overlay {
            PixelRect(MacFanMetrics.radiusL)
                .strokeBorder(style == .pocket ? theme.ink : Color.macFanStroke, lineWidth: style == .pocket ? 4 : 2)
                .allowsHitTesting(false)
        }
        .environment(\.pixelTheme, theme)
    }

    /// The widest arrangement that fits: with the long field, the short one,
    /// none, or the words under the figure.
    private func sheet(_ theme: PixelTheme, @ViewBuilder figure: () -> some View) -> some View {
        let figure = figure()
        return ViewThatFits(in: .horizontal) {
            ForEach([60, 36, 0], id: \.self) { columns in
                HStack(alignment: .bottom, spacing: 32) {
                    figure
                    words.frame(minWidth: 200, idealWidth: 240, maxWidth: .infinity, alignment: .leading)
                    if columns > 0 { DotField(rows: 14, columns: columns, usesAccent: theme.style != .paper) }
                }
            }
            VStack(alignment: .leading, spacing: 16) {
                figure
                words
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.ground)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            HeroVerdict(font: .system(size: 22, weight: .semibold), identifier: "dashboard")
            HeroReason(identifier: "dashboard")
            TrendText()
        }
    }
}

/// Why the verdict is what it is.
private struct HeroReason: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let identifier: String

    var body: some View {
        Text(MachineVerdict(thermal: thermal, coder: coder).reason)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(theme.label)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("\(identifier)-reason")
    }
}
