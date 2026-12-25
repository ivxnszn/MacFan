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

    static let animationFast: TimeInterval = 0.18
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

    // Consistent inner paddings for premium cards (Apple-like generous but precise)
    static let cardPadding: CGFloat = 16
    static let cardPaddingS: CGFloat = 12
    static let cardPaddingL: CGFloat = 20

}

// The window keeps one night-blue ground, because charts need a stable field.
// Every accent is a tone from the island ramps, so a colour means the same
// thing in the popover, on the island and in a chart.
extension Color {
    static let macFanCanvas = Color(hex: MacFanTone.canvas)
    static let macFanSurface = Color(hex: MacFanTone.surface)
    static let macFanSurfaceHigh = Color(hex: MacFanTone.surfaceHigh)
    static let macFanRaised = Color(hex: MacFanTone.raised)
    static let macFanStroke = Color(hex: MacFanTone.stroke)
    static let macFanPrimary = Color(hex: MacFanTone.primary)
    static let macFanSecondary = Color(hex: MacFanTone.secondary)
    static let macFanMuted = Color(hex: MacFanTone.muted)

    static let macFanBlue = Color(hex: MacFanTone.blue)
    static let macFanSky = Color(hex: MacFanTone.sky)
    static let macFanCyan = Color(hex: MacFanTone.cyan)
    static let macFanMint = Color(hex: MacFanTone.mint)
    static let macFanIndigo = Color(hex: MacFanTone.indigo)
    static let macFanViolet = Color(hex: MacFanTone.violet)
    static let macFanVioletLight = Color(hex: MacFanTone.rose)
    static let macFanPurple = Color(hex: MacFanTone.purple)
    static let macFanAmber = Color(hex: MacFanTone.amber)
    static let macFanAmberLight = Color(hex: MacFanTone.amberLight)
    static let macFanCoral = Color(hex: MacFanTone.coral)
}

// MARK: - Typography scale
// Jersey 10 carries titles and large readings. Running text and small figures
// stay in the system face, where they are easier to read. Ten points is the
// floor for visible text.
extension Font {
    static let macFanLargeTitle = Font.pixel(37)
    static let macFanTitle1 = Font.pixel(37)
    static let macFanTitle2 = Font.pixel(28)
    static let macFanHeadline = Font.system(size: 14, weight: .semibold)
    static let macFanBody = Font.system(size: 13, weight: .regular)
    static let macFanCallout = Font.system(size: 12, weight: .regular)
    static let macFanSubhead = Font.system(size: 12, weight: .medium)
    static let macFanCaption = Font.system(size: 11, weight: .medium)

    /// Jersey 10 is drawn on a grid of 75 units in a 1400-unit em. Its pixels
    /// are only sharp at sizes where one of them is a whole half-point, so
    /// every request snaps to the nearest such size.
    static func pixel(_ size: CGFloat) -> Font {
        let step: CGFloat = 1_400 / 75 / 2
        return .custom("Jersey10-Regular", fixedSize: max(2, (size / step).rounded()) * step)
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
    static let macFanInspection = Font.system(size: 11, weight: .medium, design: .default)
}

// Typography view modifiers for consistency — all dashboard text should use these
// for a uniform premium SF Pro (system) feel with proper weights, tracking, and digit handling.
extension View {
    func macFanLargeTitle() -> some View { font(.macFanLargeTitle) }
    func macFanTitle1() -> some View { font(.macFanTitle1) }
    func macFanTitle2() -> some View { font(.macFanTitle2) }
    func macFanHeadline() -> some View { font(.macFanHeadline) }
    func macFanBody() -> some View { font(.macFanBody) }
    func macFanCallout() -> some View { font(.macFanCallout) }
    func macFanSubhead() -> some View { font(.macFanSubhead) }
    func macFanCaption() -> some View { font(.macFanCaption) }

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

    /// Applies the lightweight, 144Hz-friendly numeric digit morph for smooth live value changes.
    /// Use on any Text showing updating temperatures, RPMs, %, loads, battery, etc.
    /// Pair with .animation(.easeOut(duration: 0.22), value: rawValue) on an ancestor for best results.
    /// Avoid on static or Canvas-drawn numbers.
    func macFanLiveNumberTransition() -> some View {
        self.contentTransition(.numericText())
    }

    /// Dedicated for chart axis, tick labels, legends. Crisp on dark HUDs.
    func macFanChartLabel() -> some View {
        font(.macFanChartAxis)
            .foregroundStyle(Color.macFanMuted)
            .kerning(0.25)
    }

    /// Chart/HUD value or inspection label (e.g. hovered point values).
    func macFanChartValue() -> some View {
        font(.macFanChartValue)
            .monospacedDigit()
            .kerning(-0.05)
    }

    /// Premium inspection / HUD pill used on chart scrubs. Feels special when it appears.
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
    var thermalBand: ThermalBand? = nil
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
        PixelGlyph(rows: IslandSprites.fan[rpm < 1 ? 1 : 0], pixel: pixel).foregroundStyle(color)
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
                        .macFanLiveNumberTransition()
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

// MARK: - Premium recap components (for ThermalBriefCard, Overview summaries, and consistent glance UIs)
// Reusable, scannable, use DesignSystem typography/metrics/colors. Lightweight. Actionable context.

/// Compact, premium metric tile for key stats in recap headers and glance rows.
/// Compact metric used by recap and overview statlets. Icon optional for visual weight.
/// Always monospaced digits on value. Supports sublabel for context (e.g. "of range").
struct RecapMetric: View {
    let label: String
    let value: String
    let tint: Color
    var icon: String? = nil
    var sublabel: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.macFanCallout)
                        .foregroundStyle(tint.opacity(0.9))
                }
                Text(label)
                    .macFanSubhead()
                    .textCase(.uppercase)
            }
            Text(value)
                .macFanNumber(20, weight: .semibold)
                .foregroundStyle(tint)
                .macFanLiveNumberTransition()
            if let sublabel {
                Text(sublabel)
                    .macFanCallout()
                    .foregroundStyle(Color.macFanMuted)
            }
        }
        .frame(minWidth: 72, alignment: .leading)
    }
}

/// Lightweight Canvas mini-gauge for % based glance values (e.g. cool ratio, effort, coverage).
/// Rounded pill fill, premium subtle gradient + inner stroke. 144Hz friendly, no heavy views.
struct MiniPercentGauge: View {
    let fraction: Double   // 0...1
    let tint: Color
    let label: String?     // e.g. "COOL"
    var height: CGFloat = 9

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label {
                Text(label).macFanSectionLabel()
            }
            PixelBar(fraction: fraction, tint: tint, height: height)
        }
    }
}
