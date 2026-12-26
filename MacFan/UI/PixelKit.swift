import SwiftUI

/// The active five-tone ramp, as colours.
struct PixelTheme: Equatable {
    let mood: PixelMood

    /// Backgrounds.
    var ink: Color { tone(0) }
    /// Raised surfaces and quiet frames.
    var low: Color { tone(1) }
    /// Bars and other marks that carry a value.
    var mid: Color { tone(2) }
    /// Secondary text.
    var soft: Color { tone(3) }
    /// Primary text and the selected state.
    var bright: Color { tone(4) }

    private func tone(_ index: Int) -> Color { Color(hex: mood.ramp[index]) }
}

extension Color {
    init(hex: UInt32) {
        let (red, green, blue) = PixelMood.components(hex)
        self.init(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }
}

private struct PixelThemeKey: EnvironmentKey {
    static let defaultValue = PixelTheme(mood: .cool)
}

extension EnvironmentValues {
    var pixelTheme: PixelTheme {
        get { self[PixelThemeKey.self] }
        set { self[PixelThemeKey.self] = newValue }
    }
}

/// A rectangle whose corners step down in two-point pixels. It takes a corner
/// radius so call sites can speak the usual size vocabulary.
struct PixelRect: InsettableShape {
    /// How far each pixel row is pulled in, from the outer edge inwards.
    private let insets: [CGFloat]
    private var inset: CGFloat = 0
    private static let pixel: CGFloat = 2

    init(_ radius: CGFloat = 8) {
        insets = radius >= 14 ? [3, 1, 1] : radius >= 8 ? [2, 1] : radius >= 3 ? [1] : []
    }

    func inset(by amount: CGFloat) -> PixelRect {
        var copy = self
        copy.inset += amount
        return copy
    }

    func path(in frame: CGRect) -> Path {
        let rect = frame.insetBy(dx: inset, dy: inset)
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let pixel = Self.pixel
        let room = min(rect.width, rect.height) / 2 / pixel
        let steps = room >= CGFloat(insets.count) ? insets : (room >= 1 ? [1] : [])
        guard !steps.isEmpty else { return Path(rect) }

        // One quarter, walked from the side towards the top.
        var corner: [CGPoint] = [CGPoint(x: 0, y: CGFloat(steps.count) * pixel)]
        for row in steps.indices.reversed() {
            corner.append(CGPoint(x: steps[row] * pixel, y: CGFloat(row + 1) * pixel))
            corner.append(CGPoint(x: steps[row] * pixel, y: CGFloat(row) * pixel))
        }

        var points = corner.map { CGPoint(x: rect.minX + $0.x, y: rect.minY + $0.y) }
        points += corner.reversed().map { CGPoint(x: rect.maxX - $0.x, y: rect.minY + $0.y) }
        points += corner.map { CGPoint(x: rect.maxX - $0.x, y: rect.maxY - $0.y) }
        points += corner.reversed().map { CGPoint(x: rect.minX + $0.x, y: rect.maxY - $0.y) }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

extension Path {
    static func pixelLine(_ points: [CGPoint], dash: PixelTrace.Dash? = nil) -> Path {
        Path { $0.addRects(PixelTrace.line(points, dash: dash)) }
    }

    static func pixelArea(_ points: [CGPoint], to baseline: CGFloat) -> Path {
        Path { $0.addRects(PixelTrace.area(points, to: baseline)) }
    }

    static func pixelDot(at center: CGPoint, size: CGFloat = 6) -> Path {
        Path(PixelTrace.dot(at: center, size: size))
    }
}

/// One sprite, one colour. Fills with the current foreground style.
struct PixelGlyph: View {
    let rows: [String]
    var pixel: CGFloat = 2

    init(_ icon: PixelIcon, pixel: CGFloat = 2) {
        self.init(rows: icon.rows, pixel: pixel)
    }

    init(rows: [String], pixel: CGFloat = 2) {
        self.rows = rows
        self.pixel = pixel
    }

    var body: some View {
        SpriteShape(rows: rows)
            .frame(width: CGFloat(rows.first?.count ?? 0) * pixel, height: CGFloat(rows.count) * pixel)
            .accessibilityHidden(true)
    }

    private struct SpriteShape: Shape {
        let rows: [String]

        func path(in rect: CGRect) -> Path {
            let columns = rows.first?.count ?? 0
            guard columns > 0 else { return Path() }
            let size = rect.width / CGFloat(columns)
            var path = Path()
            for (y, row) in rows.enumerated() {
                // Runs instead of single cells: no seams between pixels.
                var start: Int?
                for (x, character) in (row + ".").enumerated() {
                    if character == "#", start == nil { start = x }
                    if character != "#", let from = start {
                        path.addRect(CGRect(x: rect.minX + CGFloat(from) * size, y: rect.minY + CGFloat(y) * size, width: CGFloat(x - from) * size, height: size))
                        start = nil
                    }
                }
            }
            return path
        }
    }
}

/// A level drawn in two-point pixels. The leading edge dissolves through the
/// same dither matrix as the island, so the end of the bar is the reading.
struct PixelBar: View {
    let fraction: Double
    var tint: Color
    var track: Color = .white.opacity(0.08)
    var height: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let pixel: CGFloat = 2
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(track))
            let value = fraction.isFinite ? min(1, max(0, fraction)) : 0
            let columns = Int(size.width / pixel), rows = Int((size.height / pixel).rounded(.up))
            let filled = Int((Double(columns) * value).rounded())
            guard filled > 0 else { return }
            let edge = min(4, filled / 2)
            var path = Path()
            path.addRect(CGRect(x: 0, y: 0, width: CGFloat(filled - edge) * pixel, height: size.height))
            for step in 0..<edge {
                let density = Float(edge - step) / Float(edge + 1)
                for row in 0..<rows where density > PixelDither.thresholds[(row & 7) * 8 + (step & 7)] {
                    path.addRect(CGRect(x: CGFloat(filled - edge + step) * pixel, y: CGFloat(row) * pixel, width: pixel, height: pixel))
                }
            }
            context.fill(path, with: .color(tint))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The small text button of the dashboard and the settings.
struct MacFanSmallButton: View {
    let title: String
    var isSelected = false
    var isWide = false
    let action: () -> Void

    init(_ title: String, isSelected: Bool = false, isWide: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.isWide = isWide
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .macFanSubhead()
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(maxWidth: isWide ? .infinity : nil)
                .frame(height: isWide ? 30 : 26)
        }
        .buttonStyle(PixelButtonStyle(isSelected: isSelected))
    }
}

/// Buttons on a mood-coloured surface: a stepped frame that inverts when
/// selected. Nothing glows and nothing slides.
struct PixelButtonStyle: ButtonStyle {
    var isSelected = false
    @Environment(\.pixelTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, theme: theme, isSelected: isSelected, isEnabled: isEnabled)
    }

    private struct Face: View {
        let configuration: Configuration
        let theme: PixelTheme
        let isSelected: Bool
        let isEnabled: Bool
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(isSelected ? theme.ink : theme.bright)
                .background(isSelected ? theme.bright : (isHovering && isEnabled ? theme.low : theme.low.opacity(0.45)), in: PixelRect(6))
                .overlay { PixelRect(6).strokeBorder(isSelected ? theme.bright : theme.low, lineWidth: 2) }
                .offset(y: configuration.isPressed ? 1 : 0)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { isHovering = $0 }
        }
    }
}
