import SwiftUI

/// The CPU temperature in the figures of a style.
struct HeroTemperature: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let celsius: Double?
    let face: PixelFace
    let size: CGFloat
    var tracking: CGFloat = 0
    /// Colours the figures instead of the degree sign.
    var tintsFigures = false
    let identifier: String

    var body: some View {
        let reading = celsius.map { settings.temperatureUnit.degrees($0).filter { $0 != "°" } }
        (Text(verbatim: reading ?? PixelFace.missing).foregroundStyle(tintsFigures ? theme.accent : theme.ink)
            + Text(verbatim: "°").foregroundStyle(theme.accent))
            .font(face.font(size))
            .kerning(tracking)
            .lineLimit(1)
            .fixedSize()
            .trimmedToCapitals(face, size)
            // Without its empty side the first figure starts where the words do.
            .padding(.leading, -face.bearing(of: reading?.first ?? "-") * size)
            .accessibilityLabel(LocalizedCopy.text("CPU temperature"))
            .accessibilityValue(celsius.map(settings.temperatureUnit.degreesWithUnit) ?? LocalizedCopy.text("No reading"))
            .accessibilityIdentifier("\(identifier)-temperature")
    }
}

extension MachineVerdict {
    @MainActor
    init(thermal: ThermalLiveState, coder: CoderLiveState, trend: TrendCopy) {
        self.init(
            mood: thermal.mood,
            thermalPressure: thermal.isUnderPressure,
            averageFanRPM: thermal.snapshot.averageActualRPM,
            hasFans: !thermal.snapshot.fans.isEmpty,
            heating: ProjectEnergyGrouping.heating(coder.projectEnergy, limit: 1).first,
            systemWatts: coder.systemWatts,
            change: trend.change == nil ? nil : trend.text
        )
    }
}

/// The figures of a liquid-crystal screen. The dots that are off still show.
struct DotMatrixTemperature: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let celsius: Double?
    var cell: CGFloat = 14
    let identifier: String

    private static let places = 3

    var body: some View {
        let reading = celsius.map { settings.temperatureUnit.degrees($0) } ?? "—"
        let figures = DotDigits.places(reading, count: Self.places)
        let ink = theme.ink, cell = cell, step = CGFloat(DotDigits.columns) + 0.5
        PixelDrawing { context, _ in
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
            context.fill(off, color: ink.opacity(0.07))
            context.fill(on, color: ink)
        }
        .frame(width: CGFloat(Self.places) * step * cell + 2 + cell * 1.5, height: CGFloat(DotDigits.rows) * cell)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(LocalizedCopy.text("CPU temperature"))
        .accessibilityValue(celsius.map(settings.temperatureUnit.degreesWithUnit) ?? LocalizedCopy.text("No reading"))
        .accessibilityIdentifier("\(identifier)-temperature")
    }
}
