import SwiftUI

/// The buttons of the popover. Each style has its own body for them; all of
/// them answer on the frame of the press.
struct PopoverButtonStyle: ButtonStyle {
    enum Role: Equatable {
        /// The one large button.
        case primary
        case mode(isSelected: Bool)
        /// Ports and the footer.
        case quiet
    }

    let role: Role
    /// Something is under way, so the large button looks held down.
    var isHeld = false
    @Environment(\.pixelTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, role: role, isHeld: isHeld, theme: theme, isEnabled: isEnabled)
    }

    private struct Face: View {
        let configuration: Configuration
        let role: Role
        let isHeld: Bool
        let theme: PixelTheme
        let isEnabled: Bool
        @State private var isHovering = false

        private var isPressed: Bool { configuration.isPressed }
        private var isAwake: Bool { isHovering && isEnabled }

        var body: some View {
            Group {
                switch role {
                case .primary: primary
                case .mode(let isSelected): mode(isSelected)
                case .quiet: quiet
                }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
        }

        @ViewBuilder
        private var primary: some View {
            let label = configuration.label.foregroundStyle(theme.onAction)
            switch theme.style {
            case .horizon:
                label
                    .background(theme.action.opacity(isAwake && !isPressed ? 0.92 : 1), in: PixelRect(14))
                    .offset(y: isPressed ? 2 : 0)
            case .paper, .lines:
                label
                    .background(theme.action.opacity(isPressed ? 0.8 : isAwake ? 0.9 : 1))
            case .pocket:
                PocketKey(label: label, face: theme.action, light: 0xff9a78, shade: 0xc9421b, edge: 0x7e2408, isDown: isPressed || isHeld)
            }
        }

        @ViewBuilder
        private func mode(_ isSelected: Bool) -> some View {
            switch theme.style {
            case .horizon:
                configuration.label
                    .foregroundStyle(isSelected || isAwake ? theme.ink : theme.label)
                    .background(isPressed ? theme.track : isAwake ? theme.raised : .clear)
                    .overlay(alignment: .bottom) { theme.ink.frame(height: 4).opacity(isSelected ? 1 : 0) }
            case .paper:
                configuration.label
                    .foregroundStyle(isSelected || isAwake ? theme.ink : theme.label)
                    .background(isPressed ? theme.track : isAwake ? theme.raised : .clear)
                    .overlay { Rectangle().strokeBorder(theme.ink, lineWidth: 2).opacity(isSelected ? 1 : 0) }
            case .pocket:
                PocketKey(
                    label: configuration.label.foregroundStyle(isSelected ? theme.raised : theme.ink),
                    face: isSelected ? theme.label : Color(hex: 0xf4f2ff),
                    light: isSelected ? 0x2b2749 : 0xffffff, shade: isSelected ? 0x4b4578 : 0x938cc4, edge: 0x6f689f,
                    isDown: isPressed || isSelected
                )
            case .lines:
                configuration.label
                    .foregroundStyle(isSelected || isAwake ? theme.ink : theme.label)
                    .background(isPressed || isSelected ? theme.raised : isAwake ? theme.track : .clear)
                    .overlay(alignment: .top) { theme.ink.frame(height: 3).opacity(isSelected ? 1 : 0) }
            }
        }

        private var quiet: some View {
            configuration.label
                .foregroundStyle(theme.ink)
                .background(isPressed || isAwake ? theme.track : theme.raised, in: PixelRect(theme.style == .horizon ? 4 : 0))
                .offset(y: isPressed ? 1 : 0)
        }
    }
}

/// A key with a side. Pressed, or held by the mode it stands for, it goes down.
private struct PocketKey<Label: View>: View {
    let label: Label
    let face: Color
    let light: UInt32
    let shade: UInt32
    let edge: UInt32
    let isDown: Bool

    private static var travel: CGFloat { 5 }

    var body: some View {
        label
            .background(face)
            .overlay(alignment: .top) { Color(hex: light).frame(height: 3) }
            .overlay(alignment: .leading) { Color(hex: light).frame(width: 3) }
            .overlay(alignment: .bottom) { Color(hex: shade).frame(height: 3) }
            .overlay(alignment: .trailing) { Color(hex: shade).frame(width: 3) }
            .offset(y: isDown ? Self.travel : 0)
            .padding(.bottom, Self.travel)
            .background { Color(hex: edge).padding(.top, Self.travel) }
    }
}

extension ControlLiveState {
    var letsOwnerSetSpeed: Bool { capability.canAttemptControl && isExpertUnlocked }
}

/// Every fan at once, on a scale from standing still to the maximum. With
/// Manual unlocked the handle sets the speed; otherwise it only shows it.
struct FanGauge: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var theme
    @State private var width: CGFloat = 1
    @GestureState private var dragged: Double?
    @State private var isPointed = false

    static let height: CGFloat = 22
    private static let handle: CGFloat = 10

    private var isInteractive: Bool {
        control.letsOwnerSetSpeed && !thermal.snapshot.fans.isEmpty
    }

    /// Where the handle stands: under the finger, at the speed on its way or in
    /// force, or at the speed measured now.
    private var handleShare: Double {
        if let dragged { return dragged }
        let chosen: [Int: Double]
        if control.pendingMode == .expert, !control.expertUsesCurve {
            chosen = control.expertRPM
        } else if control.activeMode == .expert {
            chosen = control.appliedTargets
        } else {
            return thermal.fanShare
        }
        let targets = thermal.snapshot.fans.compactMap { fan in chosen[fan.id].map { $0 / max(1, fan.maximumRPM) } }
        return targets.isEmpty ? thermal.fanShare : targets.reduce(0, +) / Double(targets.count)
    }

    var body: some View {
        let share = thermal.fanShare, handleX = handleShare * (width - Self.handle)
        ZStack(alignment: .leading) {
            theme.track.frame(height: 5)
            theme.ink.frame(width: max(0, share * width), height: 5)
            // Where the maximum is.
            theme.ink.frame(width: 2, height: 9).offset(x: width - 2)
            // While macOS decides, the handle waits for the pointer.
            if isInteractive, control.activeMode == .expert || control.pendingMode == .expert || isPointed || dragged != nil {
                theme.ink.frame(width: Self.handle, height: Self.height).offset(x: handleX)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: isInteractive ? Self.height : 9)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .contentShape(Rectangle())
        .onHover { isPointed = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($dragged) { value, dragged, _ in dragged = Self.share(at: value.location.x, width: width) }
                .onEnded { model.setManualSpeed(share: Self.share(at: $0.location.x, width: width)) },
            including: isInteractive ? .all : .subviews
        )
        .focusable(isInteractive, interactions: .activate)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            guard isInteractive else { return .ignored }
            model.setManualSpeed(share: handleShare + (press.key == .rightArrow ? 0.05 : -0.05))
            return .handled
        }
        .help(isInteractive ? LocalizedCopy.text("Drag to set the speed of every fan") : "")
        .accessibilityRepresentation {
            if isInteractive {
                Slider(value: Binding(get: { handleShare }, set: { model.setManualSpeed(share: $0) }), in: 0...1, step: 0.05) {
                    Text(LocalizedCopy.text("Fan speed"))
                }
                // On narrow gauges the label can wrap and move the accessibility
                // target below the track. Keep the name and match the hit area.
                .labelsHidden()
                .frame(width: width, height: Self.height)
            }
        }
    }

    private static func share(at x: CGFloat, width: CGFloat) -> Double {
        Double(min(1, max(0, (x - handle / 2) / max(1, width - handle))))
    }
}
