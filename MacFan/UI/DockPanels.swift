import SwiftUI

/// What a mode can be told, right above its button.
struct DockPanelView: View {
    @Environment(\.pixelTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let router: DashboardRouter

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let panel = router.panel {
                Group {
                    switch panel {
                    case .smart: SmartPanel().frame(width: 460)
                    case .manual: ManualPanel().frame(width: 620)
                    }
                }
                .padding(20)
                .background(theme.ground)
                .overlay { Rectangle().strokeBorder(theme.ink, lineWidth: 2) }
                .overlay(alignment: .topTrailing) {
                    Button { router.panel = nil } label: {
                        Text(verbatim: "×").font(.system(size: 17, weight: .semibold)).frame(width: 34, height: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.label)
                    .padding(4)
                    .accessibilityLabel(LocalizedCopy.text("Close"))
                    .accessibilityIdentifier("dock-panel-close")
                }
                .padding(.leading, PanoramaLayout.margin)
                .padding(.bottom, 10)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .contain)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: router.panel)
    }
}

/// When Smart steps in, and whether it starts with the Mac.
private struct SmartPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme

    private static var marks: [(policy: SmartBoostPolicy, name: String)] {
        [(.comfort, LocalizedCopy.text("Cool lap")), (.balanced, LocalizedCopy.text("Balanced")), (.quiet, LocalizedCopy.text("Quiet"))]
    }
    private static let range = 60.0...95

    var body: some View {
        let unit = settings.temperatureUnit, policy = control.smartBoostPolicy
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(LocalizedCopy.text("Smart steps in at")).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                Figure(unit.degrees(policy.triggerCelsius), size: .large)
            }
            .frame(height: 30)
            VStack(spacing: 4) {
                PixelSlider(
                    value: Binding(get: { control.smartBoostPolicy.triggerCelsius }, set: { control.smartBoostPolicy = .nearest(to: $0) }),
                    range: Self.range, step: 1, label: LocalizedCopy.text("Temperature where Smart steps in"), spoken: unit.degreesWithUnit
                )
                GeometryReader { proxy in
                    ForEach(Self.marks, id: \.name) { mark in
                        let share = (mark.policy.triggerCelsius - Self.range.lowerBound) / (Self.range.upperBound - Self.range.lowerBound)
                        let isChosen = policy.triggerCelsius == mark.policy.triggerCelsius
                        Button { control.smartBoostPolicy = mark.policy } label: {
                            VStack(spacing: 3) {
                                (isChosen ? theme.ink : theme.label).frame(width: 2, height: 6)
                                Text(mark.name).font(.system(size: 12, weight: isChosen ? .semibold : .regular)).foregroundStyle(isChosen ? theme.ink : theme.label)
                            }
                            .fixedSize()
                            .frame(width: 72, height: 30)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(x: 5 + (proxy.size.width - 10) * share, y: 15)
                        .accessibilityIdentifier("smart-preset-\(Int(mark.policy.triggerCelsius))")
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
                .frame(height: 30)
            }
            Remark(LocalizedCopy.format(
                "Full speed above %@, then back to macOS %@ after it has cooled by %@.", unit.degreesWithUnit(policy.triggerCelsius),
                Readout.duration(policy.cooldownHold), unit.deltaWithUnit(policy.cooldownDelta)
            ))
            theme.track.frame(height: 2)
            Toggle(LocalizedCopy.text("Start Smart at every launch"), isOn: Binding(
                get: { control.keepCoolAtLaunch },
                set: { isOn in
                    if isOn, control.activeMode != .smartBoost { model.engageComfortCooling() } else { control.keepCoolAtLaunch = isOn }
                }
            ))
            .toggleStyle(PixelSwitchStyle())
            .accessibilityIdentifier("smart-at-launch")
        }
        .disabled(!control.capability.canAttemptControl)
    }
}

/// A speed for each fan, or a curve that follows the temperature. What is set
/// here goes to the fans when the handle is let go.
private struct ManualPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(\.pixelTheme) private var theme
    @Environment(AppSettings.self) private var settings
    @State private var curveFan: Int?

    var body: some View {
        @Bindable var control = control
        let limit = settings.temperatureUnit.degreesWithUnit(ManualHeatGuard.limit)
        let fans = thermal.snapshot.fans
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 2) {
                UnderlinedChoice(title: LocalizedCopy.text("Fixed speed"), isSelected: !control.expertUsesCurve) { follow(curve: false) }
                    .accessibilityIdentifier("manual-fixed")
                UnderlinedChoice(title: LocalizedCopy.text("Curve"), isSelected: control.expertUsesCurve) { follow(curve: true) }
                    .accessibilityIdentifier("manual-curve")
            }
            .padding(.leading, -10)
            if control.expertUsesCurve {
                if fans.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(fans) { fan in SmallButton(fan.name, isSelected: fan.id == (curveFan ?? fans[0].id)) { curveFan = fan.id } }
                    }
                }
                if let fan = fans.first(where: { $0.id == curveFan }) ?? fans.first {
                    CurveEditor(fan: fan) { model.applyManual() }.id(fan.id)
                    Remark(LocalizedCopy.format("Drag a point. Short peaks are smoothed out. From %@ on, the fans run at full speed.", limit))
                }
            } else {
                ForEach(fans) { fan in speed(fan) }
                Remark(LocalizedCopy.format("Auto gives the fans back to macOS at any moment. From %@ on, they run at full speed.", limit))
            }
        }
        .disabled(!control.capability.canAttemptControl || !control.isExpertUnlocked)
    }

    private func follow(curve: Bool) {
        guard control.expertUsesCurve != curve else { return }
        control.expertUsesCurve = curve
        model.applyManual()
    }

    private func speed(_ fan: FanReading) -> some View {
        let chosen = control.expertRPM[fan.id] ?? max(fan.minimumRPM, fan.actualRPM)
        return HStack(spacing: 14) {
            Text(fan.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).frame(width: 120, alignment: .leading)
            PixelSlider(
                value: Binding(get: { chosen }, set: { control.expertRPM[fan.id] = min(max($0, fan.minimumRPM), fan.maximumRPM) }),
                range: fan.minimumRPM...max(fan.minimumRPM + 1, fan.maximumRPM), step: 25, label: fan.name, spoken: Readout.rpm
            ) { model.applyManual() }
            Figure(Readout.grouped(chosen, step: 25), unit: LocalizedCopy.text("RPM")).frame(width: 96, alignment: .trailing)
            HStack(spacing: 4) {
                ForEach([0.5, 0.75, 1], id: \.self) { share in
                    SmallButton(share == 1 ? LocalizedCopy.text("Max") : Readout.percent(share * 100)) {
                        control.expertRPM[fan.id] = min(max(fan.maximumRPM * share, fan.minimumRPM), fan.maximumRPM)
                        model.applyManual()
                    }
                }
            }
        }
        .frame(height: 32)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("manual-fan-\(fan.id)")
    }
}

/// The fan curve, dragged directly. The thin line is the temperature it answers to.
private struct CurveEditor: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let fan: FanReading
    let onCommit: () -> Void
    @State private var grabbed: Int?

    private static let coldest = 30.0, hottest = 95.0
    private static let height: CGFloat = 150

    var body: some View {
        let points = control.expertCurves[fan.id]?.points ?? [], unit = settings.temperatureUnit
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let size = proxy.size, theme = theme, places = points.map { place($0, in: size) }
                let now = thermal.curveCelsius.map { x($0, in: size) }
                ZStack(alignment: .topLeading) {
                    PixelDrawing { context, size in
                        context.fill(Path(CGRect(origin: .zero, size: size)), color: theme.raised)
                        guard let first = places.first, let last = places.last else { return }
                        let line = [CGPoint(x: 0, y: first.y)] + places + [CGPoint(x: size.width - 2, y: last.y)]
                        context.fill(.pixelArea(line, to: size.height), color: theme.track)
                        context.fill(.pixelLine(line), color: theme.ink)
                        if let now { context.fill(Path(CGRect(x: now, y: 0, width: 2, height: size.height)), color: theme.accent) }
                    }
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        let place = place(point, in: size)
                        theme.ink.frame(width: 12, height: 12)
                            .position(place)
                            .accessibilityElement()
                            .accessibilityLabel(LocalizedCopy.text("Curve point"))
                            .accessibilityValue("\(unit.degreesWithUnit(point.temperature)), \(Readout.rpm(point.rpm))")
                            .accessibilityAdjustableAction { direction in
                                nudge(index, celsius: 0, rpm: direction == .increment ? 100 : -100)
                            }
                            .accessibilityAction(named: LocalizedCopy.text("One degree later")) { nudge(index, celsius: 1, rpm: 0) }
                            .accessibilityAction(named: LocalizedCopy.text("One degree earlier")) { nudge(index, celsius: -1, rpm: 0) }
                            .focusable(index < points.count - 1, interactions: .activate)
                            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                                switch press.key {
                                case .leftArrow: nudge(index, celsius: -1, rpm: 0)
                                case .rightArrow: nudge(index, celsius: 1, rpm: 0)
                                case .upArrow: nudge(index, celsius: 0, rpm: 100)
                                default: nudge(index, celsius: 0, rpm: -100)
                                }
                                return .handled
                            }
                    }
                    if let grabbed, points.indices.contains(grabbed) {
                        let point = points[grabbed], place = place(point, in: size)
                        Text(verbatim: "\(unit.degrees(point.temperature)) · \(Readout.rpm(point.rpm))")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(theme.ground)
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(theme.ink)
                            .position(x: min(size.width - 60, max(60, place.x)), y: place.y > 40 ? place.y - 22 : place.y + 24)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let index = grabbed ?? nearest(to: drag.startLocation, among: places)
                            grabbed = index
                            guard let index else { return }
                            move(index, to: Self.coldest + Double(drag.location.x / max(1, size.width)) * (Self.hottest - Self.coldest),
                                 Double(1 - drag.location.y / max(1, size.height)) * fan.maximumRPM)
                        }
                        .onEnded { _ in
                            grabbed = nil
                            onCommit()
                        }
                )
            }
            .frame(height: Self.height)
            HStack {
                Text(unit.degrees(Self.coldest))
                Spacer()
                Text(LocalizedCopy.format("up to %@", Readout.rpm(fan.maximumRPM)))
                Spacer()
                Text(unit.degrees(Self.hottest))
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.label)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(LocalizedCopy.format("%@ curve", fan.name))
    }

    private func x(_ celsius: Double, in size: CGSize) -> CGFloat {
        size.width * CGFloat(min(1, max(0, (celsius - Self.coldest) / (Self.hottest - Self.coldest))))
    }

    private func place(_ point: FanCurvePoint, in size: CGSize) -> CGPoint {
        CGPoint(x: x(point.temperature, in: size), y: size.height * CGFloat(1 - min(1, point.rpm / max(1, fan.maximumRPM))))
    }

    /// The last point belongs to the hardware: 95 degrees always asks for the maximum.
    private func nearest(to location: CGPoint, among places: [CGPoint]) -> Int? {
        places.dropLast().enumerated().min { distance($0.element, location) < distance($1.element, location) }.flatMap {
            distance($0.element, location) < 60 ? $0.offset : nil
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// One step with the keyboard or VoiceOver.
    private func nudge(_ index: Int, celsius: Double, rpm: Double) {
        guard let points = control.expertCurves[fan.id]?.points, points.indices.contains(index) else { return }
        move(index, to: points[index].temperature + celsius, points[index].rpm + rpm)
        onCommit()
    }

    private func move(_ index: Int, to celsius: Double, _ rpm: Double) {
        guard var curve = control.expertCurves[fan.id], curve.points.indices.contains(index), index < curve.points.count - 1 else { return }
        // A point stays between its neighbours, so no two of them ever merge.
        let low = index > 0 ? curve.points[index - 1].temperature + 1 : Self.coldest, high = curve.points[index + 1].temperature - 1
        guard low <= high else { return }
        curve.points[index].temperature = min(high, max(low, celsius.rounded()))
        let floor = index > 0 ? curve.points[index - 1].rpm : fan.minimumRPM
        curve.points[index].rpm = min(curve.points[index + 1].rpm, max(floor, (rpm / 25).rounded() * 25))
        control.expertCurves[fan.id] = curve.validated(minimumRPM: fan.minimumRPM, maximumRPM: fan.maximumRPM)
    }
}
