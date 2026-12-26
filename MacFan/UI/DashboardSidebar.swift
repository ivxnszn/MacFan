import AppKit
import SwiftUI

/// Navigation, control state, modes and fans. Everything that changes a fan
/// lives here.
struct DashboardSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Binding var selectedTab: DashboardTab
    @Binding var showExpertConfirmation: Bool
    @Binding var showClearHistoryConfirmation: Bool
    @State private var isSmartBoostExpanded = false
    @State private var isManualExpanded = false
    /// Local focus only; the helper still receives a complete validated target map.
    @State private var selectedFanID: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var navigationSelection

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
                identityRow
                navigation
                statusCard
                coolBurstButton
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().overlay(Color.white.opacity(0.05))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: MacFanMetrics.spacing) {

                VStack(alignment: .leading, spacing: MacFanMetrics.spacingXS) {
                    Text(LocalizedCopy.text("Cooling mode")).macFanSectionLabel()
                    ForEach([FanMode.system, .smartBoost, .max, .expert]) { mode in
                        SidebarModeButton(
                            mode: mode,
                            activeMode: control.activeMode,
                            isEnabled: mode == .system || control.pendingMode == nil || control.pendingMode == mode,
                            isPending: control.pendingMode == mode
                        ) {
                            if mode == .expert, !control.isExpertUnlocked {
                                showExpertConfirmation = true
                            } else {
                                if mode != .system && !control.capability.canControl {
                                    model.forceCapabilityRefresh()
                                }
                                model.activate(mode)
                            }
                        }
                    }

                }

                comfortCoolCard

                DisclosureGroup(isExpanded: $isSmartBoostExpanded) {
                    smartBoostCard
                        .padding(.top, 8)
                } label: {
                    disclosureLabel(
                        title: LocalizedCopy.text("Smart Boost settings"),
                        icon: "thermometer.high",
                        detail: settings.temperatureUnit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius)
                    )
                }
                .tint(Color.macFanSecondary)

                VStack(alignment: .leading, spacing: MacFanMetrics.spacingXS) {
                    Text(LocalizedCopy.text("Fan bank")).macFanSectionLabel()
                    if thermal.snapshot.fans.isEmpty {
                        Text(LocalizedCopy.text("No live fan reading yet."))
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                    } else {
                        ForEach(thermal.snapshot.fans) { fan in
                            Button {
                                selectedFanID = fan.id
                                isManualExpanded = true
                            } label: {
                                FanMeter(fan: fan, isSelected: selectedFanID == fan.id)
                                    .padding(MacFanMetrics.cardPaddingS)
                                    .background(Color.white.opacity(0.025), in: PixelRect(MacFanMetrics.radius))
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            .overlay {
                                PixelRect(MacFanMetrics.radius)
                                    .strokeBorder(selectedFanID == fan.id ? Color.macFanAmber.opacity(0.45) : Color.white.opacity(0.06), lineWidth: 1)
                            }
                            .accessibilityIdentifier("fan-select-\(fan.id)")
                            .accessibilityHint(LocalizedCopy.text("Select this fan for manual tuning"))
                        }
                    }
                }

                DisclosureGroup(isExpanded: $isManualExpanded) {
                    manualTuningSection
                        .padding(.top, 8)
                } label: {
                    disclosureLabel(
                        title: LocalizedCopy.text("Manual controls"),
                        icon: control.isExpertUnlocked ? "slider.horizontal.3" : "lock.fill",
                        detail: control.isExpertUnlocked ? LocalizedCopy.text("Unlocked") : LocalizedCopy.text("Protected")
                    )
                }
                .tint(Color.macFanSecondary)

                HStack(spacing: 6) {
                    Button(LocalizedCopy.text("Clear history"), role: .destructive) { showClearHistoryConfirmation = true }
                        .buttonStyle(MacFanPressableStyle(pressedScale: 0.95))
                        .macFanCaption()
                        .foregroundStyle(Color.macFanMuted)
                    Spacer()
                    Text(LocalizedCopy.text("Local"))
                        .macFanCaption()
                        .foregroundStyle(Color.macFanMuted)
                }
                }
                .padding(18)
            }
        }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: MacFanMetrics.spacingXS) {
            Text(LocalizedCopy.text("Dashboard"))
                .macFanSectionLabel()
                .padding(.horizontal, 4)

            ForEach(DashboardTab.allCases) { tab in
                Button {
                    guard selectedTab != tab else { return }
                    selectedTab = tab
                    MacFanHaptics.tick()
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: tab.icon)
                            .macFanLabel(tracking: 0.3)
                            .foregroundStyle(selectedTab == tab ? Color.macFanVioletLight : Color.macFanSecondary)
                            .frame(width: 24)
                        Text(tab.title)
                            .macFanSubhead()
                            .foregroundStyle(selectedTab == tab ? Color.macFanPrimary : Color.macFanSecondary)
                        Spacer()
                        if selectedTab == tab {
                            LiveDot(color: .macFanVioletLight)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 32)
                    .background {
                        if selectedTab == tab {
                            PixelRect(11)
                                .fill(Color.macFanViolet.opacity(0.14))
                                .matchedGeometryEffect(id: "sidebar-navigation-selection", in: navigationSelection)
                                .overlay {
                                    PixelRect(11)
                                        .strokeBorder(Color.macFanViolet.opacity(0.24), lineWidth: 1)
                                }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(MacFanPressableStyle())
                .macFanHoverLift()
                .accessibilityIdentifier("dashboard-tab-\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
                .keyboardShortcut(tab == .now ? "1" : tab == .history ? "2" : "3", modifiers: .command)
            }
        }
        .animation(reduceMotion ? nil : MacFanMetrics.springSelection, value: selectedTab)
    }

    private func disclosureLabel(title: String, icon: String, detail: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .macFanSubhead()
                .foregroundStyle(Color.macFanSecondary)
                .frame(width: 18)
            Text(title)
                .macFanSubhead()
                .foregroundStyle(Color.macFanPrimary)
            Spacer()
            Text(detail)
                .macFanCaption()
                .foregroundStyle(Color.macFanMuted)
        }
        .contentShape(Rectangle())
    }

    private var identityRow: some View {
        HStack(spacing: 13) {
            ZStack {
                PixelRect(13)
                    .fill(Color.macFanRaised)
                PixelGlyph(rows: IslandSprites.salamander)
                    .foregroundStyle(Color.macFanCoral)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text("MacFan")
                    .macFanTitle2()
                    .foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.text("Thermal control"))
                    .macFanCallout()
                    .foregroundStyle(Color.macFanSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(thermal.snapshot.displayTemperature.map { settings.temperatureUnit.degrees($0.celsius) } ?? "—")
                    .macFanNumber(20, weight: .semibold)
                    .foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.text("CPU"))
                    .macFanCaption()
                    .kerning(1)
                    .foregroundStyle(Color.macFanMuted)
            }
        }
        .padding(.bottom, 2)
    }

    private var statusCard: some View {
        let capability = control.capability
        let tint: Color = capability.canControl ? .macFanMint : .macFanAmberLight
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LiveDot(color: tint)
                Text(capability.title)
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanPrimary)
                    .accessibilityIdentifier("control-status-title")
            }
            Text(capability.detail)
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !capability.canAttemptControl, capability != .monitoring {
                HStack(spacing: 6) {
                    MacFanSmallButton(LocalizedCopy.text("Set up"), action: SettingsOpener.show)
                    MacFanSmallButton(LocalizedCopy.text("Check again")) { model.forceCapabilityRefresh() }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MacFanMetrics.cardPaddingS)
        .background(Color.white.opacity(0.035), in: PixelRect(MacFanMetrics.radius))
        .overlay {
            PixelRect(MacFanMetrics.radius)
                .strokeBorder(Color.white.opacity(0.065), lineWidth: 1)
        }
        .help(capability.howToFix)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("control-status-card")
    }

    @ViewBuilder
    private var coolBurstButton: some View {
        if let until = control.coolBurstUntil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(until.timeIntervalSince(context.date)))
                MacFanSmallButton(
                    LocalizedCopy.format("Stop Cool Burst · %@", String(format: "%d:%02d", remaining / 60, remaining % 60)),
                    isSelected: true, isWide: true
                ) { model.stopCoolBurst() }
            }
            .accessibilityIdentifier("sidebar-cool-burst")
        } else if control.capability.canAttemptControl {
            MacFanSmallButton(LocalizedCopy.text("Max for 10 min"), isWide: true) {
                model.startCoolBurst()
                MacFanHaptics.success()
            }
            .disabled(control.pendingMode != nil)
            .accessibilityLabel(LocalizedCopy.text("Start a 10-minute Cool Burst"))
            .accessibilityIdentifier("sidebar-cool-burst")
        }
    }

    /// One-tap comfort cooling — set it once and MacFan keeps the chassis off
    /// the owner's lap automatically, across restarts. Backed by the failsafed
    /// Smart Boost engine.
    private var comfortCoolCard: some View {
        let on = control.keepCoolAtLaunch
        let tint = Color.macFanCyan
        return Button {
            if on { model.stopComfortCooling() } else { model.engageComfortCooling() }
            MacFanHaptics.success()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "snowflake")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(on ? tint : Color.macFanSecondary)
                    .frame(width: 34, height: 34)
                    .background((on ? tint : Color.white).opacity(on ? 0.18 : 0.05), in: PixelRect(10))
                    .macFanEngagePulse(isActive: on, accent: tint, cornerRadius: 10, maxScale: 1.6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedCopy.text("Keep my lap cool"))
                        .macFanSubhead()
                        .foregroundStyle(Color.macFanPrimary)
                    Text(comfortSubtitle)
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                ZStack {
                    PixelRect(4).fill(on ? tint : Color.white.opacity(0.12)).frame(width: 38, height: 22)
                    PixelRect(4).fill(on ? Color.macFanCanvas : Color.macFanSecondary).frame(width: 14, height: 14).offset(x: on ? 8 : -8)
                }
            }
            .padding(10)
            .background(on ? tint.opacity(0.08) : Color.white.opacity(0.025), in: PixelRect(12))
            .overlay { PixelRect(12).strokeBorder(on ? tint.opacity(0.30) : Color.white.opacity(0.06), lineWidth: on ? 1 : 0.5) }
        }
        .buttonStyle(MacFanPressableStyle(pressedScale: 0.985))
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80), value: on)
        .accessibilityLabel(on ? LocalizedCopy.text("Keep my lap cool, on") : LocalizedCopy.text("Keep my lap cool, off"))
        .accessibilityHint(LocalizedCopy.format("Automatically ramps the fans at %@ and holds them for five minutes", settings.temperatureUnit.degreesWithUnit(80)))
    }

    private var comfortSubtitle: String {
        if control.keepCoolWaitsForHeat {
            return LocalizedCopy.format("Keep cool steps in at %@", settings.temperatureUnit.degreesWithUnit(SmartBoostPolicy.comfort.triggerCelsius))
        }
        if control.keepCoolAtLaunch {
            return control.capability.canAttemptControl
                ? LocalizedCopy.format("On · fans ramp at %@, hold 5 min", settings.temperatureUnit.degreesWithUnit(80))
                : LocalizedCopy.text("Armed · starts when control is ready")
        }
        return LocalizedCopy.format("Ramps fans at %@, holds 5 min. Stays on across restarts.", settings.temperatureUnit.degreesWithUnit(80))
    }

    private var smartBoostCard: some View {
        @Bindable var control = control
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(LocalizedCopy.text("Smart Boost")).macFanSectionLabel()
                Spacer()
                Text(control.smartBoostStatus == .inactive
                     ? settings.temperatureUnit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius)
                     : control.smartBoostStatus.title.uppercased())
                    .macFanNumber(10, weight: .semibold)
                    .foregroundStyle(Color.macFanVioletLight)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.macFanViolet.opacity(0.14), in: PixelRect(7))
                    .overlay { PixelRect(7).strokeBorder(Color.macFanViolet.opacity(0.26), lineWidth: 1) }
            }
            HStack(spacing: 6) {
                ForEach([SmartBoostPolicy.comfort, .balanced, .quiet], id: \.triggerCelsius) { preset in
                    let selected = control.smartBoostPolicy == preset
                    Button(preset.presetName ?? "") {
                        control.smartBoostPolicy = preset
                    }
                    .buttonStyle(MacFanPressableStyle(pressedScale: 0.94))
                    .macFanCaption()
                    .foregroundStyle(selected ? Color.macFanPrimary : Color.macFanSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(selected ? Color.macFanBlue.opacity(0.18) : Color.white.opacity(0.04), in: PixelRect(7))
                    .overlay { PixelRect(7).strokeBorder(selected ? Color.macFanBlue.opacity(0.32) : Color.white.opacity(0.06), lineWidth: selected ? 1 : 0.5) }
                }
            }
            .disabled(!control.capability.canAttemptControl)
            .padding(.top, 12)
            Slider(value: $control.smartBoostPolicy.triggerCelsius, in: 60...95, step: 1)
                .tint(.macFanBlue)
                .disabled(!control.capability.canAttemptControl)
                .padding(.top, 10)
            Text(control.capability.canAttemptControl
                 ? LocalizedCopy.format("Arms at %@, requests Max only while hot, then eases back to Auto %d min after it cools %@.", settings.temperatureUnit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius), Int(control.smartBoostPolicy.cooldownHold / 60), settings.temperatureUnit.deltaWithUnit(control.smartBoostPolicy.cooldownDelta))
                 : LocalizedCopy.text("Control required for Smart Boost."))
                .macFanCallout()
                .lineSpacing(2)
                .foregroundStyle(Color.macFanSecondary)
                .padding(.top, 10)
        }
        .opacity(control.capability.canAttemptControl ? 1 : 0.55)
        .padding(MacFanMetrics.cardPaddingS)
        .background(Color.white.opacity(0.025), in: PixelRect(MacFanMetrics.radius))
        .overlay { PixelRect(MacFanMetrics.radius).strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
    }

    @ViewBuilder
    private var manualTuningSection: some View {
        if !control.capability.canAttemptControl {
            Text(LocalizedCopy.text("Per-fan controls stay unavailable while the helper is missing or another controller is active."))
                .macFanCallout()
                .foregroundStyle(Color.macFanMuted)
        } else if control.isExpertUnlocked {
            VStack(alignment: .leading, spacing: 10) {
                Text(LocalizedCopy.text("Manual tuning")).macFanSectionLabel()
                fanSelectionStrip
                expertControls
            }
            .padding(MacFanMetrics.cardPaddingS)
            .background(Color.white.opacity(0.025), in: PixelRect(MacFanMetrics.radius))
            .overlay { PixelRect(MacFanMetrics.radius).strokeBorder(Color.macFanAmber.opacity(0.18), lineWidth: 1) }
        } else {
            Button { showExpertConfirmation = true } label: {
                HStack(spacing: 9) {
                    Image(systemName: "lock.open")
                        .macFanHeadline()
                    Text(LocalizedCopy.text("Unlock manual control"))
                        .macFanHeadline()
                }
                .foregroundStyle(Color.macFanAmberLight)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    Color.macFanAmber.opacity(0.07),
                    in: PixelRect(MacFanMetrics.radius)
                )
                .overlay { PixelRect(MacFanMetrics.radius).strokeBorder(Color.macFanAmber.opacity(0.26), lineWidth: 1) }
            }
            .buttonStyle(MacFanPressableStyle())
        }
    }

    @ViewBuilder
    private var expertControls: some View {
        @Bindable var control = control
        if thermal.snapshot.fans.isEmpty {
            Text(LocalizedCopy.text("Fan telemetry is required before targets can be edited."))
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
        } else {
            let fan = thermal.snapshot.fans.first(where: { $0.id == selectedFanID }) ?? thermal.snapshot.fans[0]
            fanControlCard(for: fan)
            Text(LocalizedCopy.text("Apply keeps every other fan at its current safe target."))
                .macFanCaption()
                .foregroundStyle(Color.macFanMuted)
            Toggle(LocalizedCopy.text("Use temperature curve"), isOn: $control.expertUsesCurve)
                .macFanLabel(tracking: 0.6)
                .tint(.macFanAmber)
            if control.expertUsesCurve { expertCurveSummary }
            Button { model.activate(.expert) } label: {
                HStack {
                    Image(systemName: control.expertUsesCurve ? "point.topleft.down.to.point.bottomright.curvepath" : "fanblades.fill")
                    Text(control.expertUsesCurve ? LocalizedCopy.text("Apply temperature curve") : LocalizedCopy.text("Apply manual speeds"))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .macFanLabel(tracking: 0.4)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(MacFanPressableStyle(pressedScale: 0.98))
            .foregroundStyle(Color.macFanCanvas)
            .background(Color.macFanAmber, in: PixelRect(9))
            .accessibilityIdentifier("apply-manual-speeds")
        }
    }

    private var fanSelectionStrip: some View {
        let fans = thermal.snapshot.fans
        let selection = selectedFanID ?? fans.first?.id
        return VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedCopy.text("Tune one fan"))
                .macFanCaption()
                .foregroundStyle(Color.macFanSecondary)
            HStack(spacing: 5) {
                ForEach(fans) { fan in
                    let selected = selection == fan.id
                    Button {
                        selectedFanID = fan.id
                        MacFanHaptics.tick()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "fanblades.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text(fan.name)
                                .lineLimit(1)
                        }
                        .macFanCaption()
                        .foregroundStyle(selected ? Color.macFanPrimary : Color.macFanSecondary)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(selected ? Color.macFanAmber.opacity(0.16) : Color.white.opacity(0.035), in: PixelRect(7))
                        .overlay { PixelRect(7).strokeBorder(selected ? Color.macFanAmber.opacity(0.42) : Color.white.opacity(0.07), lineWidth: selected ? 1 : 0.5) }
                    }
                    .buttonStyle(MacFanPressableStyle(pressedScale: 0.96))
                    .accessibilityIdentifier("manual-fan-\(fan.id)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder
    private func fanControlCard(for fan: FanReading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(fan.name).macFanLabel(tracking: 0.8).foregroundStyle(Color.macFanPrimary)
                Spacer()
                Text(Readout.rpm(control.expertRPM[fan.id] ?? fan.actualRPM))
                    .macFanNumber(11, weight: .bold)
                    .foregroundStyle(Color.macFanAmberLight)
            }
            Slider(
                value: Binding(
                    get: { control.expertRPM[fan.id] ?? max(fan.minimumRPM, fan.actualRPM) },
                    set: { control.expertRPM[fan.id] = min(max($0, fan.minimumRPM), fan.maximumRPM) }
                ),
                in: fan.minimumRPM...max(fan.minimumRPM + 1, fan.maximumRPM),
                step: 25
            )
            .tint(.macFanAmber)
            HStack(spacing: 6) {
                Text("\(Int(fan.minimumRPM))")
                    .macFanCaption()
                    .foregroundStyle(Color.macFanMuted)
                Spacer()
                ForEach([0.5, 0.75, 1.0], id: \.self) { fraction in
                    ManualPresetButton(title: fraction == 1 ? "Max" : Readout.percent(fraction * 100)) {
                        setExpertTarget(fan: fan, fraction: fraction)
                    }
                }
                Spacer()
                Text("\(Int(fan.maximumRPM))")
                    .macFanCaption()
                    .foregroundStyle(Color.macFanMuted)
            }
        }
        .padding(MacFanMetrics.cardPaddingS)
        .background(Color.white.opacity(0.03), in: PixelRect(MacFanMetrics.radiusS))
    }

    private func setExpertTarget(fan: FanReading, fraction: Double) {
        let value = fan.maximumRPM * fraction
        control.expertRPM[fan.id] = min(max(value, fan.minimumRPM), fan.maximumRPM)
    }

    private var expertCurveSummary: some View {
        let curves = control.expertCurves
        let unit = settings.temperatureUnit
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(thermal.snapshot.fans) { fan in
                if let curve = curves[fan.id] {
                    DisclosureGroup(LocalizedCopy.format("%@ curve", fan.name)) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(curve.points.enumerated()), id: \.offset) { index, point in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(LocalizedCopy.format("%@  ·  %d RPM", unit.degreesWithUnit(point.temperature), Int(point.rpm.rounded())))
                                        .macFanNumber(11, weight: .regular)
                                        .foregroundStyle(Color.macFanSecondary)
                                    Slider(
                                        value: curveBinding(fan: fan, index: index, keyPath: \.temperature),
                                        in: 30...95,
                                        step: 1
                                    )
                                    .tint(.macFanViolet)
                                    .accessibilityLabel(LocalizedCopy.text("Curve temperature"))
                                    .accessibilityValue(unit.degreesWithUnit(point.temperature))
                                    Slider(
                                        value: curveBinding(fan: fan, index: index, keyPath: \.rpm),
                                        in: fan.minimumRPM...max(fan.minimumRPM + 1, fan.maximumRPM),
                                        step: 25
                                    )
                                    .tint(.macFanAmber)
                                    .accessibilityLabel(LocalizedCopy.text("Curve fan speed"))
                                    .accessibilityValue(Readout.rpm(point.rpm))
                                }
                            }
                        }
                        .padding(.top, 5)
                    }
                    .macFanSubhead()
                    .tint(.macFanSecondary)
                }
            }
            Text(LocalizedCopy.format("The %@ point is always pinned to the reported maximum RPM.", unit.degreesWithUnit(95)))
                .macFanCaption()
                .foregroundStyle(Color.macFanMuted)
        }
        .padding(MacFanMetrics.spacingS)
        .background(Color.white.opacity(0.03), in: PixelRect(MacFanMetrics.radiusS))
    }

    private func curveBinding(fan: FanReading, index: Int, keyPath: WritableKeyPath<FanCurvePoint, Double>) -> Binding<Double> {
        Binding(
            get: {
                guard let curve = control.expertCurves[fan.id], curve.points.indices.contains(index) else {
                    return keyPath == \.temperature ? 30 : fan.minimumRPM
                }
                return curve.points[index][keyPath: keyPath]
            },
            set: { value in
                guard var curve = control.expertCurves[fan.id], curve.points.indices.contains(index) else { return }
                curve.points[index][keyPath: keyPath] = value
                control.expertCurves[fan.id] = curve.validated(minimumRPM: fan.minimumRPM, maximumRPM: fan.maximumRPM)
            }
        )
    }
}

struct SidebarModeButton: View {
    let mode: FanMode
    let activeMode: FanMode
    let isEnabled: Bool
    var isPending = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isActive: Bool { activeMode == mode }
    /// Each mode owns its accent, so engaging Max glows coral, Smart violet,
    /// Manual amber and Auto blue — the press reads as a distinct event.
    private var accent: Color { mode.uiAccent }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                PixelGlyph(mode.pixelIcon)
                    .foregroundStyle(isActive ? accent : Color.macFanSecondary)
                    .frame(width: 34, height: 34)
                    .background(
                        isActive ? accent.opacity(0.20) : Color.white.opacity(0.05),
                        in: PixelRect(10)
                    )
                    .macFanEngagePulse(isActive: isActive, accent: accent, cornerRadius: 10, maxScale: 1.12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(mode.uiTitle)
                        .macFanSubhead()
                        .foregroundStyle(isActive ? Color.macFanPrimary : Color.macFanPrimary.opacity(0.82))
                    Text(mode.uiSubtitle)
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                }
                Spacer()
                if isPending {
                    ProgressView()
                        .controlSize(.small)
                        .tint(accent)
                        .transition(.opacity)
                } else if isActive {
                    PixelGlyph(.check)
                        .foregroundStyle(accent)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.35).combined(with: .opacity))
                } else if !isEnabled {
                    PixelGlyph(.lock, pixel: 1.5)
                        .foregroundStyle(Color.macFanMuted)
                        .frame(width: 18, height: 18)
                } else {
                    PixelRect(4)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 2)
                        .frame(width: 18, height: 18)
                        .transition(.opacity)
                }
            }
            .animation(
                reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86),
                value: isActive
            )
            .animation(reduceMotion ? nil : MacFanMetrics.springFast, value: isPending)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(isActive ? Color.white.opacity(0.07) : Color.white.opacity(0.025), in: PixelRect(12))
            .overlay {
                PixelRect(12)
                    .strokeBorder(isActive ? accent.opacity(0.28) : Color.white.opacity(0.055), lineWidth: isActive ? 1 : 0.5)
            }
        }
        .buttonStyle(MacFanPressableStyle(pressedScale: 0.98))
        .macFanHoverSpecial()
        .disabled(!isEnabled)
        .opacity(isEnabled || isPending ? 1 : 0.48)
        .accessibilityHint(isEnabled ? mode.subtitle : LocalizedCopy.text("Click to try control. The hardware check runs only after an explicit request."))
        .help(isEnabled ? mode.subtitle : LocalizedCopy.text("Click to try control. The hardware check runs only after an explicit request."))
        .accessibilityIdentifier("mode-\(mode.rawValue)")
    }
}

struct ManualPresetButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(MacFanPressableStyle(pressedScale: 0.92))
            .macFanLabel(tracking: 0.3)
            .foregroundStyle(Color.macFanAmberLight)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.macFanAmber.opacity(0.10), in: PixelRect(4))
            .overlay { PixelRect(4).strokeBorder(Color.macFanAmber.opacity(0.24), lineWidth: 1) }
    }
}
