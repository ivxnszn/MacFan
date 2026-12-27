import AppKit
import SwiftUI

/// Shared layout tokens. New code should reach for these instead of ad-hoc
/// literals; values follow an 8-point rhythm with half-steps where the design
/// needs them.
enum MacFanMetrics {
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacing: CGFloat = 16
    static let spacingL: CGFloat = 24

    static let radiusS: CGFloat = 8
    static let radius: CGFloat = 12
    static let radiusL: CGFloat = 16

    static let animation: TimeInterval = 0.3

    // Short, highly damped motion keeps feedback immediate on a trackpad.
    static let springResponse: Double = 0.28
    static let springDamping: Double = 0.82
    static let springFast: Animation = .spring(response: 0.22, dampingFraction: 0.85)
    static let springStandard: Animation = .spring(response: MacFanMetrics.springResponse, dampingFraction: MacFanMetrics.springDamping)

    static let springPress: Animation = .spring(response: 0.18, dampingFraction: 0.90)
    static let springRelease: Animation = .spring(response: 0.30, dampingFraction: 0.86)
    static let springSelection: Animation = .spring(response: 0.22, dampingFraction: 0.85)

    static let pressScale: CGFloat = 0.985
    static let pressOffsetY: CGFloat = 0.7
    static let pressBrightness: Double = -0.015

    static let hoverScale: CGFloat = 1.003
    static let hoverBrightness: Double = 0.012

    static let cardPadding: CGFloat = 16
    static let cardPaddingS: CGFloat = 12
    static let cardPaddingL: CGFloat = 20

}

// The windows keep one ground, because charts need a stable field. The style
// chooses it, and every accent stays readable on it.
extension Color {
    static var macFanCanvas: Color { Color(hex: WindowTones.current.canvas) }
    static var macFanSurface: Color { Color(hex: WindowTones.current.surface) }
    static var macFanSurfaceHigh: Color { Color(hex: WindowTones.current.surfaceHigh) }
    static var macFanRaised: Color { Color(hex: WindowTones.current.raised) }
    static var macFanStroke: Color { Color(hex: WindowTones.current.stroke) }
    static var macFanPrimary: Color { Color(hex: WindowTones.current.primary) }
    static var macFanSecondary: Color { Color(hex: WindowTones.current.secondary) }
    static var macFanMuted: Color { Color(hex: WindowTones.current.muted) }

    static var macFanBlue: Color { Color(hex: WindowTones.current.blue) }
    static var macFanSky: Color { Color(hex: WindowTones.current.sky) }
    static var macFanCyan: Color { Color(hex: WindowTones.current.cyan) }
    static var macFanMint: Color { Color(hex: WindowTones.current.mint) }
    static var macFanIndigo: Color { Color(hex: WindowTones.current.indigo) }
    static var macFanViolet: Color { Color(hex: WindowTones.current.violet) }
    static var macFanVioletLight: Color { Color(hex: WindowTones.current.rose) }
    static var macFanPurple: Color { Color(hex: WindowTones.current.purple) }
    static var macFanAmber: Color { Color(hex: WindowTones.current.amber) }
    static var macFanAmberLight: Color { Color(hex: WindowTones.current.amberLight) }
    static var macFanCoral: Color { Color(hex: WindowTones.current.coral) }

    /// A veil of the text colour, for quiet frames and grounds. It darkens a
    /// light style and lightens a dark one.
    static func macFanTint(_ opacity: Double) -> Color { macFanPrimary.opacity(opacity) }
}

// MARK: - Typography scale
// A pixel face carries titles and large readings. Running text and small figures
// stay in the system face, where they are easier to read. Ten points is the
// floor for visible text.
extension Font {
    static var macFanLargeTitle: Font { .pixel(37) }
    static var macFanTitle1: Font { .pixel(37) }
    static var macFanTitle2: Font { .pixel(28) }
    static let macFanHeadline = Font.system(size: 14, weight: .semibold)
    static let macFanBody = Font.system(size: 13, weight: .regular)
    static let macFanCallout = Font.system(size: 12, weight: .regular)
    static let macFanSubhead = Font.system(size: 12, weight: .medium)
    static let macFanCaption = Font.system(size: 11, weight: .medium)

    /// The pixel face of the chosen style. `size` speaks the scale of Jersey 10;
    /// Geist Pixel is taller for its size, so it is set smaller.
    static func pixel(_ size: CGFloat) -> Font {
        switch AppStyle.current {
        case .horizon, .pocket: PixelFace.jersey10.font(size)
        case .paper, .lines: PixelFace.geist.font(size < 20 ? 14 : max(26, size * 0.74))
        }
    }

    /// A live reading. `size` speaks the system scale; the pixel face is
    /// smaller for its size, so it is enlarged to the same optical height.
    static func macFanNumeric(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        size < 15 ? .system(size: size, weight: weight) : .pixel(size * 1.32)
    }

    // Chart / HUD / inspection optimized (crisper at small sizes on dark canvas)
    static let macFanChartAxis = Font.system(size: 10, weight: .medium, design: .default)
    static let macFanChartTick = Font.system(size: 10, weight: .regular, design: .default)
    static let macFanChartValue = Font.system(size: 11, weight: .semibold, design: .default)
}

/// The pixel fonts and their grids. A font pixel is only sharp when it is a
/// whole half-point, so every size snaps to the nearest one that is.
enum PixelFace: String, CaseIterable {
    /// Sturdy and coarse: titles and medium figures.
    case jersey10 = "Jersey10-Regular"
    /// The same letters on a finer grid, for large figures.
    case jersey25 = "Jersey25-Regular"
    /// Thin and technical: the figures of Paper and Lines.
    case geist = "GeistPixel-Square"

    /// Units of the em, and of one pixel, the ascent, the descent and the capitals.
    private var metrics: (em: CGFloat, pixel: CGFloat, ascent: CGFloat, descent: CGFloat, capitals: CGFloat) {
        switch self {
        case .jersey10: (1_400, 75, 1_125, 375, 750)
        case .jersey25: (1_230, 30, 988, 242, 750)
        case .geist: (1_000, 38, 1_005, 295, 722)
        }
    }

    /// The nearest size whose pixels are whole half-points.
    func snapped(_ size: CGFloat) -> CGFloat {
        let step = metrics.em / metrics.pixel / 2
        return max(1, (size / step).rounded()) * step
    }

    func font(_ size: CGFloat) -> Font { .custom(rawValue, fixedSize: snapped(size)) }

    func roomAbove(_ size: CGFloat) -> CGFloat { snapped(size) * (metrics.ascent - metrics.capitals) / metrics.em }
    func roomBelow(_ size: CGFloat) -> CGFloat { snapped(size) * metrics.descent / metrics.em }
}

extension View {
    func macFanLargeTitle() -> some View { font(.macFanLargeTitle) }
    func macFanTitle1() -> some View { font(.macFanTitle1) }
    func macFanTitle2() -> some View { font(.macFanTitle2) }
    func macFanHeadline() -> some View { font(.macFanHeadline) }
    func macFanBody() -> some View { font(.macFanBody) }
    func macFanCallout() -> some View { font(.macFanCallout) }
    func macFanSubhead() -> some View { font(.macFanSubhead) }
    func macFanCaption() -> some View { font(.macFanCaption) }

    /// Cuts the line box down to the capitals, so a figure sits where the layout
    /// puts it and not where the margins of its font do.
    func trimmedToCapitals(_ face: PixelFace, _ size: CGFloat) -> some View {
        padding(.top, -face.roomAbove(size)).padding(.bottom, -face.roomBelow(size))
    }

    /// Compact label with restrained tracking. Wide letter spacing is reserved
    /// for the handful of uppercase section labels.
    func macFanLabel(tracking: CGFloat = 0.25, uppercase: Bool = false) -> some View {
        font(.macFanCaption)
            .kerning(tracking)
            .textCase(uppercase ? .uppercase : .none)
    }

    func macFanHeroNumeric(size: CGFloat = 44) -> some View {
        macFanNumber(size)
    }

    /// Live values (temperatures, RPM, percentages).
    func macFanNumber(_ size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        font(.macFanNumeric(size: size, weight: weight))
            .monospacedDigit()
            .lineLimit(1)
    }

    func macFanDisplayNumber(_ size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        macFanNumber(size, weight: weight)
    }

    /// Chart/HUD value or inspection label (e.g. hovered point values).
    func macFanChartValue() -> some View {
        font(.macFanChartValue)
            .monospacedDigit()
            .kerning(-0.05)
    }

    /// The value that follows the pointer on a chart.
    func macFanInspectionPill() -> some View {
        self
            .font(.macFanChartValue)
            .monospacedDigit()
            .kerning(-0.05)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.macFanRaised, in: PixelRect(4))
            .overlay(PixelRect(4).strokeBorder(Color.macFanStroke.opacity(0.35), lineWidth: 1))
    }

    /// Tiny crisp tick / axis annotation (used in Canvas draws).
    func macFanChartTick() -> some View {
        font(.macFanChartTick)
            .foregroundStyle(Color.macFanMuted.opacity(0.92))
            .kerning(0.1)
    }

    /// Cheap hover acknowledgement for actionable controls. It never adds a
    /// layer, shadow, or texture, so scrolling beneath the pointer stays calm.
    func macFanHoverLift(scale: CGFloat = MacFanMetrics.hoverScale, grainBoost: CGFloat = 0) -> some View {
        modifier(MacFanHoverLift(scale: scale, grainBoost: grainBoost))
    }
}

private struct MacFanHoverLift: ViewModifier {
    let scale: CGFloat
    let grainBoost: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(!reduceMotion && isHovering ? min(scale, 1.004) : 1)
            .brightness(isHovering ? MacFanMetrics.hoverBrightness : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: isHovering)
            .onHover { hovering in isHovering = hovering }
    }
}

extension FanMode {
    var uiTitle: String {
        switch self {
        case .system: LocalizedCopy.text("Auto")
        case .smartBoost: LocalizedCopy.text("Smart")
        case .max: LocalizedCopy.text("Max")
        case .expert: LocalizedCopy.text("Manual")
        }
    }

    var uiSubtitle: String {
        switch self {
        case .system: LocalizedCopy.text("macOS control")
        case .smartBoost: LocalizedCopy.text("Heat aware")
        case .max: LocalizedCopy.text("Full blast")
        case .expert: LocalizedCopy.text("Per-fan speed")
        }
    }

    var pixelIcon: PixelIcon {
        switch self {
        case .system: .auto
        case .smartBoost: .smart
        case .max: .max
        case .expert: .manual
        }
    }

    var uiAccent: Color {
        switch self {
        case .system: .macFanBlue
        case .smartBoost: .macFanViolet
        case .max: .macFanCoral
        case .expert: .macFanAmber
        }
    }
}

extension ControlCapability {
    var pixelIcon: PixelIcon {
        switch self {
        case .ready: .check
        case .firmwareLimited: .info
        case .monitoring: .more
        case .externalController: .warning
        case .helperUnavailable: .lock
        }
    }
}

extension ThermalBand {
    var color: Color {
        switch self {
        case .muted: .macFanMuted
        case .cool: .macFanSky
        case .indigo: .macFanIndigo
        case .violet: .macFanPurple
        case .amber: .macFanAmber
        case .hot: .macFanCoral
        }
    }
}

extension View {
    func macFanCard(padding: CGFloat = 10, radius: CGFloat = 12) -> some View {
        self.padding(padding)
            .background(Color.macFanSurfaceHigh, in: PixelRect(radius))
            .overlay { PixelRect(radius).strokeBorder(Color.macFanStroke, lineWidth: 2) }
    }

    func macFanSectionLabel() -> some View {
        font(.pixel(19))
            .foregroundStyle(Color.macFanSecondary)
    }
}

/// Default row/card press. Large surfaces move less than one point and lose a
/// little luminance, which reads as contact without forcing a new render layer.
struct MacFanPressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Icon-only buttons may pass about 0.97; rows should keep the default.
    var pressedScale: CGFloat = MacFanMetrics.pressScale

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        let scale = !reduceMotion && isPressed ? pressedScale : 1.0
        let yOff = !reduceMotion && isPressed ? MacFanMetrics.pressOffsetY : 0
        let bright = isPressed ? MacFanMetrics.pressBrightness : 0

        configuration.label
            .scaleEffect(scale)
            .offset(y: yOff)
            .brightness(bright)
            .opacity(isPressed ? 0.94 : 1)
            .animation(
                reduceMotion ? nil : (isPressed ? MacFanMetrics.springPress : MacFanMetrics.springRelease),
                value: isPressed
            )
    }
}

/// A one-shot accent ring that expands and fades the instant something
/// *engages* — a mode actually taking hold, a boost arming. It is the visual
/// half of the arrival haptic: sight and touch on the same frame. Finite and
/// transform-only, so the view returns to a fully static composite at rest;
/// fully suppressed under Reduce Motion.
struct MacFanEngagePulse: ViewModifier {
    let isActive: Bool
    var accent: Color = .macFanVioletLight
    var cornerRadius: CGFloat = 10
    var maxScale: CGFloat = 1.16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringScale: CGFloat = 1
    @State private var ringOpacity: Double = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    PixelRect(cornerRadius)
                        .strokeBorder(accent, lineWidth: 1.5)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: isActive) { _, active in
                guard active, !reduceMotion else { return }
                // Reset without animation, then animate the expansion — the
                // established "ping" pattern (see LiveDot.playArrivalPulse).
                ringScale = 1
                ringOpacity = 0.85
                withAnimation(.easeOut(duration: 0.26)) {
                    ringScale = maxScale
                    ringOpacity = 0
                }
            }
    }
}

extension View {
    /// Play a one-shot accent ring when `isActive` becomes true.
    func macFanEngagePulse(isActive: Bool, accent: Color, cornerRadius: CGFloat = 10, maxScale: CGFloat = 1.16) -> some View {
        modifier(MacFanEngagePulse(isActive: isActive, accent: accent, cornerRadius: cornerRadius, maxScale: maxScale))
    }
}

/// Subtle trackpad tick on press — the physical half of the press spring.
/// Force Touch trackpads render it; others simply ignore it.
enum MacFanHaptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
    }

    /// Deeper thunk for a completed state change — a mode actually engaging,
    /// control passing preflight. The moment of arrival, not the request.
    static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .drawCompleted)
    }
}

/// Legacy names retained for call sites; behavior is intentionally cheap.
extension View {
    func macFanHoverSpecial(scale: CGFloat = MacFanMetrics.hoverScale) -> some View {
        self.modifier(MacFanHoverSpecial(scale: scale))
    }
}

private struct MacFanHoverSpecial: ViewModifier {
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(!reduceMotion && isHovering ? min(scale, 1.004) : 1.0)
            .brightness(isHovering ? MacFanMetrics.hoverBrightness : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: isHovering)
            .onHover { hovering in isHovering = hovering }
    }
}



/// The pixel fan. It does not spin: the reading beside it is the speed.
struct SpinningFanBlades: View {
    let rpm: Double
    var pixel: CGFloat = 1.5
    var color: Color = .macFanVioletLight

    var body: some View {
        PixelGlyph(rows: PixelSprites.fan[rpm < 1 ? 1 : 0], pixel: pixel).foregroundStyle(color)
    }
}

struct MacFanBackdrop: View {
    var body: some View {
        Color.macFanCanvas
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// A status pixel.
struct LiveDot: View {
    var color: Color = .macFanMint

    var body: some View {
        color.frame(width: 6, height: 6).accessibilityHidden(true)
    }
}

struct FanMeter: View {
    let fan: FanReading
    var isSelected: Bool = false

    private var coolingPercent: Int {
        Int((fan.normalizedActual * 100).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 9) {
                    SpinningFanBlades(rpm: fan.actualRPM)
                        .frame(width: 24, height: 24)
                        .background(Color.macFanViolet.opacity(0.12), in: PixelRect(MacFanMetrics.radiusS))
                    Text(fan.name)
                        .macFanHeadline()
                        .foregroundStyle(Color.macFanPrimary)
                }
                Spacer()
                HStack(spacing: 4) {
                    Text(fan.actualRPM < 1 ? LocalizedCopy.text("Stopped") : fan.displayActual)
                        .macFanLabel(tracking: 0.6)
                        .foregroundStyle(Color.macFanSecondary)
                    if fan.actualRPM >= 1 {
                        Text(LocalizedCopy.text("RPM"))
                            .macFanCaption()
                            .foregroundStyle(Color.macFanMuted)
                    }
                }
            }
            PixelBar(fraction: fan.normalizedActual, tint: .macFanCyan)
                .overlay {
                    GeometryReader { proxy in
                        if let target = fan.normalizedFirmwareTarget {
                            Color.macFanPrimary
                                .frame(width: 2)
                                .offset(x: max(0, proxy.size.width * target - 1))
                        }
                    }
                }
            HStack {
                let targetHigh = fan.firmwareTargetRPM.map { $0 > fan.maximumRPM * 0.9 } ?? false
                Text(fan.actualRPM < 1 ? (targetHigh ? LocalizedCopy.text("Target max (ramping...)") : LocalizedCopy.text("Stopped / ramping")) : LocalizedCopy.format("%d%% of range", coolingPercent))
                    .macFanNumber(11, weight: .medium)
                    .foregroundStyle(Color.macFanSecondary)
                Spacer()
                Text(fan.firmwareTargetRPM == nil ? LocalizedCopy.text("SMC auto") : LocalizedCopy.format("SMC %@", fan.displayFirmwareTarget))
                    .macFanNumber(11, weight: .regular)
                    .foregroundStyle(Color.macFanMuted)
            }
            if fan.hasObservedOverspeed {
                Label(LocalizedCopy.text("Observed above reported maximum"), systemImage: "exclamationmark.triangle.fill")
                    .macFanLabel(tracking: 0.5)
                    .foregroundStyle(Color.macFanAmberLight)
            }
        }
        .overlay {
            if isSelected {
                PixelRect(MacFanMetrics.radiusS)
                    .strokeBorder(Color.macFanAmber.opacity(0.32), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(fan.name)
        .accessibilityValue(fan.actualRPM < 1
            ? LocalizedCopy.format("stopped or ramping, reported maximum %d RPM", Int(fan.maximumRPM))
            : LocalizedCopy.format("actual %@ RPM, reported maximum %d RPM, %@", fan.displayActual, Int(fan.maximumRPM), fan.firmwareTargetRPM.map { LocalizedCopy.format("firmware target %d RPM", Int($0.rounded())) } ?? LocalizedCopy.text("firmware automatic")))
    }
}

/// A trace in the same pixels as the charts, without axes.
struct Sparkline: View {
    let values: [Double]
    let color: Color
    /// Minimum vertical domain, in the unit of the series. Without it one
    /// degree of idle noise fills the height and reads as a thermal event.
    var minimumSpan: Double = 0

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let span = max(high - low, minimumSpan, 0.001), floor = (high + low) / 2 - span / 2
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: (size.width - 2) * CGFloat(index) / CGFloat(values.count - 1),
                    y: (size.height - 2) * CGFloat(1 - (value - floor) / span)
                )
            }
            context.fill(.pixelArea(points, to: size.height), with: .color(color.opacity(0.12)))
            context.fill(.pixelLine(points), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Recap components

/// A figure with its label and, when it helps, what it refers to.
struct RecapMetric: View {
    let label: String
    let value: String
    let tint: Color
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).macFanSectionLabel()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .macFanNumber(26, weight: .semibold)
                    .foregroundStyle(tint)
                if let note { Text(note).macFanCallout().foregroundStyle(Color.macFanMuted) }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
