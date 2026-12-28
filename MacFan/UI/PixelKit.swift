import AppKit
import SwiftUI

/// The small graphs only fill paths. Quartz draws directly into a bitmap
/// at display resolution, avoiding a GPU render pass for each tiny graph.
struct PixelDrawing: View {
    @Environment(\.displayScale) private var scale
    let render: @MainActor (CGContext, CGSize) -> Void

    var body: some View {
        GeometryReader { proxy in
            if let bitmap = image(size: proxy.size, scale: scale) {
                Image(decorative: bitmap, scale: scale).interpolation(.none)
            }
        }
    }

    /// These are small indicators. Reject invalid layout proposals before
    /// integer conversion and bound a single RGBA allocation to 16 MiB.
    func image(size: CGSize, scale: CGFloat) -> CGImage? {
        let w = (size.width * scale).rounded(.up), h = (size.height * scale).rounded(.up)
        guard scale > 0, w > 0, h > 0, w * h <= 4_194_304,
              let context = CGContext(data: nil, width: Int(w), height: Int(h),
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: h)
        context.scaleBy(x: scale, y: -scale)
        render(context, size)
        return context.makeImage()
    }
}

extension CGContext {
    @MainActor func fill(_ path: Path, color: Color) {
        setFillColor(NSColor(color).cgColor)
        addPath(path.cgPath)
        fillPath()
    }
}

/// The colours a surface paints with, and the style they belong to.
struct PixelTheme: Equatable {
    let style: AppStyle
    let palette: StylePalette

    init(style: AppStyle, palette: StylePalette) {
        self.style = style
        self.palette = palette
    }

    /// The popover and the main window, whose colours follow the temperature.
    init(style: AppStyle = .current, mood: PixelMood) {
        self.init(style: style, palette: style.palette(mood))
    }

    /// The settings, whose colours do not: nobody reads a temperature there.
    static func window(_ style: AppStyle) -> PixelTheme {
        PixelTheme(style: style, palette: style == .pocket ? .pocketCase : style.palette(.cool))
    }

    var ground: Color { Color(hex: palette.ground) }
    var ink: Color { Color(hex: palette.ink) }
    var label: Color { Color(hex: palette.label) }
    var accent: Color { Color(hex: palette.accent) }
    var track: Color { Color(hex: palette.track) }
    var raised: Color { Color(hex: palette.raised) }
    var action: Color { Color(hex: palette.action) }
    var onAction: Color { Color(hex: palette.onAction) }
}

extension Color {
    init(hex: UInt32) {
        let (red, green, blue) = PixelMood.components(hex)
        self.init(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }
}

private struct PixelThemeKey: EnvironmentKey {
    static var defaultValue: PixelTheme { .window(.current) }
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

/// Small buttons on any surface: a stepped frame that inverts when selected.
/// Nothing glows and nothing slides.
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
                .foregroundStyle(isSelected ? theme.onAction : theme.ink)
                .background(isSelected ? theme.action : (isHovering && isEnabled ? theme.track : theme.raised), in: PixelRect(6))
                .offset(y: configuration.isPressed ? 1 : 0)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { isHovering = $0 }
        }
    }
}
