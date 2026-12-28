import SwiftUI

/// The few marks every page is made of. A figure in the pixel face, a name in
/// the system face, and a bar whose blocks can be counted.

extension PixelTheme {
    /// Jersey for the two coarse styles, Geist for the two fine ones.
    var isCoarse: Bool { style == .horizon || style == .pocket }

    /// The face and the size of a figure. Three sizes are enough for the app.
    func figure(_ size: Figure.Size) -> (face: PixelFace, size: CGFloat) {
        switch size {
        case .title: isCoarse ? (.jersey25, 41) : (.geist, 39.5)
        case .large: isCoarse ? (.jersey25, 41) : (.geist, 39.5)
        case .row: isCoarse ? (.jersey10, 28) : (.geist, 26.3)
        }
    }
}

/// A value and its unit. The unit stays small and quiet.
struct Figure: View {
    enum Size { case title, large, row }

    @Environment(\.pixelTheme) private var theme
    let value: String
    var unit = ""
    var size = Size.row
    var color: Color?

    init(_ value: String, unit: String = "", size: Size = .row, color: Color? = nil) {
        (self.value, self.unit, self.size, self.color) = (value, unit, size, color)
    }

    var body: some View {
        let (face, points) = theme.figure(size)
        // "3 h 34 min" reads as two figures with their units.
        let words = unit.isEmpty ? value.split(separator: " ").map(String.init) : []
        let pairs = words.count > 1 && words.count.isMultiple(of: 2)
            ? stride(from: 0, to: words.count, by: 2).map { (words[$0], words[$0 + 1]) } : [(value == "—" ? PixelFace.missing : value, unit)]
        HStack(alignment: .firstTextBaseline, spacing: size == .row ? 4 : 5) {
            ForEach(pairs, id: \.1) { value, unit in
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(value).font(face.font(points)).trimmedToCapitals(face, points).foregroundStyle(color ?? theme.ink)
                    // Without a unit, an empty one still holds the line, so every
                    // figure of a row sits at the same height.
                    Text(unit.isEmpty ? "\u{200B}" : unit)
                        .font(.system(size: size == .row ? 12 : 13, weight: .medium))
                        .foregroundStyle(theme.label)
                        .padding(.leading, unit.isEmpty ? 0 : size == .row ? 4 : 5)
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        // One height with and without a unit, so names under figures line up.
        .frame(height: size == .row ? 19 : 29, alignment: .bottom)
    }
}

/// How hot something ran. Its colour is the one of that heat, not of today's.
struct PastPeak: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let celsius: Double

    var body: some View {
        let isHot = celsius >= ThermalEvents.hot
        Figure(
            settings.temperatureUnit.degrees(celsius),
            // One ink on the pocket machine: weaker would read as cooler.
            color: isHot && theme.style != .pocket ? Color(hex: settings.style.palette(PixelMood.current(cpuCelsius: celsius.rounded(), thermalPressure: false)).accent) : theme.ink
        )
    }
}

/// The name of a group of rows, with room for one remark or button.
struct SectionTitle<Trailing: View>: View {
    @Environment(\.pixelTheme) private var theme
    let title: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.label)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
        // One height with and without a button, so facing titles line up.
        .frame(height: 26)
    }
}

extension SectionTitle where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

/// Running text of a page.
struct Remark: View {
    @Environment(\.pixelTheme) private var theme
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(theme.label)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Watts in blocks that can be counted: one block is one watt. Every row of a
/// list shares the same scale, and it only shrinks when the list needs it.
struct WattBar: View {
    let watts: Double
    /// The highest value of the list.
    let top: Double
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        let watts = watts, top = top, tint = theme.accent, rest = theme.track, end = theme.ink
        PixelDrawing { context, size in
            let step = min(9, (size.width / CGFloat(max(1, top.rounded(.up)))).rounded(.down))
            let pitch = max(2, step), block = max(1, pitch - (pitch > 4 ? 3 : 1))
            var blocks = Path()
            let whole = Int(watts.rounded(.down)), part = CGFloat(watts - Double(whole))
            for index in 0..<whole { blocks.addRect(CGRect(x: CGFloat(index) * pitch, y: 0, width: block, height: size.height)) }
            // Less than a pixel of a watt is said by the number, unless it is all there is.
            let rest = max(whole == 0 && watts > 0 ? 1 : 0, (block * part).rounded())
            if rest > 0 { blocks.addRect(CGRect(x: CGFloat(whole) * pitch, y: 0, width: rest, height: size.height)) }
            context.fill(blocks, color: tint)
            context.fill(Path(CGRect(x: size.width - 2, y: 0, width: 2, height: size.height)), color: end)
        }
        .frame(height: 10)
        .background(alignment: .bottom) { rest.frame(height: 1).offset(y: 3) }
        .accessibilityHidden(true)
    }
}

/// A level between nothing and all of it, in ink: colour is kept for heat. The
/// tick at the end shows where all of it is.
struct LevelBar: View {
    let share: Double
    var height: CGFloat = 10
    var tint: Color?
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        let share = share.isFinite ? min(1, max(0, share)) : 0, ink = tint ?? theme.ink, track = theme.track, end = theme.ink
        PixelDrawing { context, size in
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: size.height)), color: track)
            context.fill(Path(CGRect(x: 0, y: 0, width: (size.width * share / 2).rounded() * 2, height: size.height)), color: ink)
            context.fill(Path(CGRect(x: size.width - 2, y: 0, width: 2, height: size.height)), color: end)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A small curve in square steps. A column without a reading stays empty.
struct StepCurve: View {
    let values: [Double?]
    let ceiling: Double
    var tint: Color?
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        let values = values, ceiling = ceiling, ink = tint ?? theme.accent, track = theme.track
        PixelDrawing { context, size in
            let unit: CGFloat = 3, steps = max(1, Int(size.height / unit)), width = size.width / CGFloat(max(1, values.count))
            var path = Path()
            for (column, value) in values.enumerated() {
                guard let value else { continue }
                let height = CGFloat(max(1, min(steps, Int((value / max(ceiling, 0.001) * Double(steps)).rounded())))) * unit
                let left = (CGFloat(column) * width).rounded(), right = (CGFloat(column + 1) * width).rounded()
                path.addRect(CGRect(x: left, y: size.height - height, width: right - left, height: height))
            }
            context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), color: track)
            context.fill(path, color: ink)
        }
        .accessibilityHidden(true)
    }
}

/// A handle on a track, in whole pixels. Arrow keys and VoiceOver move it too.
struct PixelSlider: View {
    @Environment(\.pixelTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: String
    let spoken: (Double) -> String
    /// The finger left the handle, or a key moved it.
    var onCommit: () -> Void = {}
    @State private var width: CGFloat = 1

    static let height: CGFloat = 22
    private static let handle: CGFloat = 10

    private var share: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? min(1, max(0, (value - range.lowerBound) / span)) : 0
    }

    var body: some View {
        let x = (share * (width - Self.handle)).rounded()
        ZStack(alignment: .leading) {
            theme.track.frame(height: 5)
            theme.ink.frame(width: x + Self.handle / 2, height: 5)
            theme.ink.frame(width: 2, height: 9).offset(x: width - 2)
            theme.ink.frame(width: Self.handle, height: Self.height).offset(x: x)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height)
        .opacity(isEnabled ? 1 : 0.45)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { set(at: $0.location.x) }
                .onEnded {
                    set(at: $0.location.x)
                    onCommit()
                },
            including: isEnabled ? .all : .subviews
        )
        .focusable(isEnabled, interactions: .activate)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            set(value + (press.key == .rightArrow ? step : -step))
            onCommit()
            return .handled
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { set($0); onCommit() }), in: range, step: step) { Text(label) }
                .labelsHidden()
                .frame(width: width, height: Self.height)
                .accessibilityValue(spoken(value))
        }
    }

    private func set(at x: CGFloat) {
        let share = Double(min(1, max(0, (x - Self.handle / 2) / max(1, width - Self.handle))))
        set(range.lowerBound + share * (range.upperBound - range.lowerBound))
    }

    private func set(_ proposed: Double) {
        let stepped = (proposed / step).rounded() * step, next = min(range.upperBound, max(range.lowerBound, stepped))
        if next != value { value = next }
    }
}

/// On or off, in two squares.
struct PixelSwitchStyle: ToggleStyle {
    @Environment(\.pixelTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    (configuration.isOn ? theme.ink : theme.track).frame(width: 40, height: 22)
                    (configuration.isOn ? theme.ground : theme.ink).frame(width: 16, height: 16).padding(3)
                }
                configuration.label.font(.system(size: 13, weight: .medium)).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A row that answers the pointer: the whole line takes a quiet ground.
struct RowButtonStyle: ButtonStyle {
    @Environment(\.pixelTheme) private var theme

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, theme: theme) }

    private struct Face: View {
        let configuration: Configuration
        let theme: PixelTheme
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .background { (configuration.isPressed ? theme.track : isHovering ? theme.raised : .clear).padding(.horizontal, -8) }
                .contentShape(Rectangle())
                .onHover { isHovering = $0 }
        }
    }
}

/// The small button of the pages.
struct SmallButton: View {
    let title: String
    var isSelected = false
    let action: () -> Void

    init(_ title: String, isSelected: Bool = false, action: @escaping () -> Void) {
        (self.title, self.isSelected, self.action) = (title, isSelected, action)
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 26)
        }
        .buttonStyle(PixelButtonStyle(isSelected: isSelected))
    }
}

/// Words of which one is chosen, with a thick line under it.
struct UnderlinedChoice: View {
    @Environment(\.pixelTheme) private var theme
    let title: String
    let isSelected: Bool
    var height: CGFloat = 28
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected || isHovering ? theme.ink : theme.label)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: height)
                .overlay(alignment: .bottom) { theme.ink.frame(height: 3).opacity(isSelected ? 1 : isHovering ? 0.35 : 0) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
