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

/// Keep the chart's layout and interaction area in the scroll view, but
/// only mount its drawing surface while it intersects the viewport.
struct VisibleCanvas: View {
    var rendersAsynchronously = false
    let renderer: (inout GraphicsContext, CGSize) -> Void
    @State private var visible = false

    var body: some View {
        Color.clear
            .overlay {
                if visible {
                    Canvas(rendersAsynchronously: rendersAsynchronously, renderer: renderer)
                }
            }
            .onGeometryChange(for: Bool.self) { proxy in
                Self.intersectsViewport(size: proxy.size, viewport: proxy.bounds(of: .scrollView))
            } action: { visible = $0 }
    }

    nonisolated static func intersectsViewport(size: CGSize, viewport: CGRect?) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        guard let viewport else { return true }
        return !viewport.intersection(CGRect(origin: .zero, size: size)).isEmpty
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

    /// The popover, whose colours follow the temperature.
    init(style: AppStyle = .current, mood: PixelMood) {
        self.init(style: style, palette: style.palette(mood))
    }

    /// The dashboard and the settings, whose colours do not.
    static var window: PixelTheme {
        let style = AppStyle.current
        return PixelTheme(style: style, palette: WindowTones.of(style).palette)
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
    static var defaultValue: PixelTheme { .window }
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
/// same dither matrix as the sky, so the end of the bar is the reading.
struct PixelBar: View {
    let fraction: Double
    var tint: Color
    var track: Color = .macFanTint(0.08)
    var height: CGFloat = 6

    var body: some View {
        PixelDrawing { context, size in
            let pixel: CGFloat = 2
            context.fill(Path(CGRect(origin: .zero, size: size)), color: track)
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
            context.fill(path, color: tint)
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
