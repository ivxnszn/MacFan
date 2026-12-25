import AppKit
import SwiftUI

/// Left control panel (premium compact): identity + nav, capability status with
/// explanation, vitals strip (sensors/fans/avg-RPM/uptime/health), quick actions micros,
/// modes + Smart/fan/expert. Uses DesignSystem everywhere. Keeps dense but readable.
struct DashboardSidebar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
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
                glanceRow
                    .padding(.top, -3)

                quickActions
                    .padding(.top, MacFanMetrics.spacingXS)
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
                            activeMode: model.activeMode,
                            isEnabled: mode == .system || model.pendingMode == nil || model.pendingMode == mode,
                            isPending: model.pendingMode == mode
                        ) {
                            if mode == .expert, !model.isExpertUnlocked {
                                showExpertConfirmation = true
                            } else {
                                if mode != .system && !model.capability.canControl {
                                    model.forceCapabilityRefresh()
                                }
                                model.activate(mode)
                            }
                        }
                    }

                    // Current mode explanation — compact, interesting context without clutter.
                    // Uses active accent for micro LiveDot. Lightweight single-line.
                    HStack(spacing: 5) {
                        LiveDot(color: model.activeMode.uiAccent.opacity(0.75))
                        Text(modeExplanation)
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 0)
                    .padding(.bottom, 2)
                }

                comfortCoolCard

                DisclosureGroup(isExpanded: $isSmartBoostExpanded) {
                    smartBoostCard
                        .padding(.top, 8)
                } label: {
                    disclosureLabel(
                        title: LocalizedCopy.text("Smart Boost settings"),
                        icon: "thermometer.high",
                        detail: settings.temperatureUnit.degreesWithUnit(model.smartBoostPolicy.triggerCelsius)
                    )
                }
                .tint(Color.macFanSecondary)

                VStack(alignment: .leading, spacing: MacFanMetrics.spacingXS) {
                    Text(LocalizedCopy.text("Fan bank")).macFanSectionLabel()
                    if model.snapshot.fans.isEmpty {
                        Text(LocalizedCopy.text("No live fan reading yet."))
                            .macFanCallout()
                            .foregroundStyle(Color.macFanSecondary)
                    } else {
                        ForEach(model.snapshot.fans) { fan in
                            Button {
                                selectedFanID = fan.id
                                isManualExpanded = true
                            } label: {
                                FanMeter(fan: fan, isSelected: selectedFanID == fan.id)
                                    .padding(MacFanMetrics.cardPaddingS)
                                    .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            .overlay {
                                RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous)
                                    .stroke(selectedFanID == fan.id ? Color.macFanAmber.opacity(0.45) : Color.white.opacity(0.06), lineWidth: 1)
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
                        icon: model.isExpertUnlocked ? "slider.horizontal.3" : "lock.fill",
                        detail: model.isExpertUnlocked ? LocalizedCopy.text("Unlocked") : LocalizedCopy.text("Protected")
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
                            Circle()
                                .fill(Color.macFanVioletLight)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 32)
                    .background {
                        if selectedTab == tab {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.macFanViolet.opacity(0.14))
                                .matchedGeometryEffect(id: "sidebar-navigation-selection", in: navigationSelection)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(Color.macFanViolet.opacity(0.24), lineWidth: 0.75)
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
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.macFanViolet)
                Image(systemName: "fanblades.fill")
                    .font(.system(size: 19, weight: .semibold, design: .default))  // SF Symbol exception - tuned size for icon
                    .foregroundStyle(.white)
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
                Text(model.snapshot.displayTemperature.map { settings.temperatureUnit.degrees($0.celsius) } ?? "—")
                    .macFanNumber(20, weight: .semibold)
                    .foregroundStyle(Color.macFanPrimary)
                Text(LocalizedCopy.text("CPU"))
                    .macFanCaption()
                    .kerning(1)
                    .foregroundStyle(Color.macFanMuted)
            }
        }
        .padding(.bottom, 2)
        .background(GrainOverlay(opacity: 0.006, density: 140, dotSize: 0.38).clipShape(RoundedRectangle(cornerRadius: 8)), alignment: .topLeading)
    }

    private var statusCard: some View {
        let cap = model.capability
        let ready = cap.canControl
        let tint: Color = ready ? .macFanMint : .macFanAmberLight
        return VStack(alignment: .leading, spacing: MacFanMetrics.spacingXS) {
            // Keep the title and the safety affordance in separate columns. The
            // old single-line row gave "Control ready" and its badge competing
            // widths, which produced the visible "Control re…" truncation.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LiveDot(color: tint)
                Text(ready ? LocalizedCopy.text("Control ready") : cap.shortReason)
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    .accessibilityIdentifier("control-status-title")
                if !cap.monitorLabel.isEmpty {
                    Text(cap.monitorLabel)
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.04), in: Capsule())
                }
                Spacer(minLength: 0)
                if ready {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.macFanMuted)
                        .help(LocalizedCopy.text("Quitting MacFan or losing its connection immediately returns every fan to Auto."))
                }
            }

            if ready {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.macFanMint)
                    Text(LocalizedCopy.text("Auto on exit · safety restore"))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                        .lineLimit(1)
                }
                .padding(.leading, 2)
            }

            // Two readable lines beat a single clipped sentence. The full
            // capability detail remains available through the card's help text.
            Text(cap.canControl ? LocalizedCopy.text("Smart Boost, Max, and Manual are ready.") : cap.canAttemptControl ? LocalizedCopy.text("Monitoring stays active. Max, Smart, Manual, or Cool Burst can run the hardware check.") : LocalizedCopy.text("Monitoring stays active; fan control is unavailable."))
                .macFanBody()
                .foregroundStyle(Color.macFanSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 2)

            if !ready {
                Text(LocalizedCopy.format("Why: %@", cap.whyMessage))
                    .macFanSubhead()
                    .foregroundStyle(Color.macFanSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 2)
                HStack(spacing: 6) {
                    Button(LocalizedCopy.text("Recheck")) { model.forceCapabilityRefresh() }
                        .buttonStyle(MacFanPressableStyle(pressedScale: 0.94))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                    Button(LocalizedCopy.text("Open Settings")) {
                        SettingsOpener.show()
                    }
                        .buttonStyle(MacFanPressableStyle(pressedScale: 0.94))
                        .macFanCallout()
                        .foregroundStyle(Color.macFanBlue)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MacFanMetrics.cardPaddingS)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous)
                .stroke(Color.white.opacity(0.065), lineWidth: 0.5)
            GrainOverlay(opacity: MacFanMetrics.grainOpacity * 0.5, density: 110, dotSize: 0.42)
                .clipShape(RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous))
        }
        .help([cap.whatItMeans, cap.whyMessage, cap.howToFix]
            .filter { !$0.isEmpty }
            .joined(separator: " "))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("control-status-card")
        .accessibilityLabel(ready ? LocalizedCopy.text("Control ready. Auto on exit.") : "\(cap.shortReason). \(cap.monitorLabel)")
    }

    /// One readable status sentence. Previous micro-capsules abbreviated
    /// sensors/fans to "s" and "f" and scaled text below the 10pt floor.
    private var glanceRow: some View {
        let sensorCount = model.snapshot.sensors.count
        let fanCount = model.snapshot.fans.count
        let ready = model.capability.canControl
        let canAttempt = model.capability.canAttemptControl
        let healthTint: Color = ready ? .macFanMint : .macFanAmberLight
        let avgRPM = model.snapshot.averageActualRPM
        let fanActivity = avgRPM.map { $0 < 1 ? LocalizedCopy.text("idle") : "\(Int($0.rounded())) RPM" } ?? LocalizedCopy.text("waiting")

        return HStack(spacing: 7) {
            Image(systemName: ready ? "checkmark.shield.fill" : (canAttempt ? "shield" : "lock.slash"))
                .macFanCaption()
                .foregroundStyle(healthTint)
            Text(ready ? LocalizedCopy.text("Ready") : model.capability.shortReason)
                .foregroundStyle(Color.macFanPrimary)
            statusDivider
            Text(LocalizedCopy.format("%d sensors", sensorCount))
            statusDivider
            Text(LocalizedCopy.format("%d fans", fanCount))
            Spacer(minLength: 6)
            Text(fanActivity)
                .monospacedDigit()
                .foregroundStyle(Color.macFanSecondary)
        }
        .macFanCaption()
        .foregroundStyle(Color.macFanSecondary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 10)
        .frame(minHeight: 34)
        .background(
            Color.macFanSurfaceHigh.opacity(0.6),
            in: RoundedRectangle(cornerRadius: MacFanMetrics.radiusS, style: .continuous)
        )
        .overlay {
            GrainOverlay(opacity: MacFanMetrics.grainOpacity * 0.55, density: 128, dotSize: 0.4)
                .clipShape(RoundedRectangle(cornerRadius: MacFanMetrics.radiusS, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: MacFanMetrics.radiusS, style: .continuous)
                .stroke(Color.macFanStroke.opacity(0.32), lineWidth: 0.5)
        }
        .help(LocalizedCopy.format("%d live sensors, %d fans, %@. Session uptime: %@", sensorCount, fanCount, fanActivity, uptimeText(ProcessInfo.processInfo.systemUptime)))
    }

    private var statusDivider: some View {
        Circle()
            .fill(Color.macFanMuted.opacity(0.55))
            .frame(width: 2.5, height: 2.5)
    }

    /// Ultra-compact quick actions using micros. Icon-forward, high-signal, premium feel.
    /// Aligned to DesignSystem: tight capsules, pressables, accents, haptics.
    private var quickActions: some View {
        let canControl = model.capability.canAttemptControl
        let hasPending = model.pendingMode != nil
        let burstActive = model.coolBurstUntil != nil

        return HStack(spacing: 5) {
            quickActionButton(
                icon: "bolt.fill",
                label: burstActive ? LocalizedCopy.text("Stop") : LocalizedCopy.text("Burst"),
                accent: .macFanCoral,
                disabled: !canControl || hasPending,
                isActive: burstActive,
                action: {
                    if burstActive { model.stopCoolBurst() } else { model.startCoolBurst() }
                    MacFanHaptics.success()
                }
            )
            .accessibilityIdentifier("sidebar-cool-burst")

            let coolOn = model.keepCoolAtLaunch
            quickActionButton(
                icon: "snowflake",
                label: LocalizedCopy.text("Cool"),
                accent: .macFanCyan,
                disabled: hasPending || (!canControl && !coolOn),
                isActive: coolOn,
                action: {
                    if coolOn { model.stopComfortCooling() } else { model.engageComfortCooling() }
                    MacFanHaptics.tick()
                }
            )
            .help(coolOn ? LocalizedCopy.text("Disable keep-cool") : LocalizedCopy.format("Keep lap cool (ramps at %@)", settings.temperatureUnit.degreesWithUnit(80)))
            .accessibilityIdentifier("sidebar-keep-cool")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quickActionButton(icon: String, label: String, accent: Color, disabled: Bool, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActive ? accent : (disabled ? Color.macFanMuted : accent))
                Text(label)
                    .macFanCaption()
                    .lineLimit(1)
                    .foregroundStyle(isActive ? Color.macFanPrimary : (disabled ? Color.macFanMuted : Color.macFanSecondary))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                isActive ? accent.opacity(0.18) : Color.white.opacity(disabled ? 0.02 : 0.045),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isActive ? accent.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 0.5)
            }
            .frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(MacFanPressableStyle(pressedScale: 0.94))
        .macFanHoverLift()
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }

    private func uptimeText(_ interval: TimeInterval) -> String {
        let secs = max(0, Int(interval))
        let h = secs / 3600
        let m = (secs % 3600) / 60
        if h >= 24 { return "\(h / 24)d \(h % 24)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    private func healthLabel(ready: Bool, band: ThermalBand, temp: Double?) -> String {
        if !ready { return "Read-only" }
        switch band {
        case .muted, .cool: return "Cool"
        case .indigo: return "Balanced"
        case .violet: return "Warm"
        case .amber: return "Elevated"
        case .hot: return "Hot"
        }
    }

    private var modeExplanation: String {
        switch model.activeMode {
        case .system: LocalizedCopy.text("macOS decides fan speeds for balance and quiet.")
        case .smartBoost: LocalizedCopy.text("Heat-aware: boosts only while needed, then eases.")
        case .max: LocalizedCopy.text("Full blast on every fan. Highest airflow.")
        case .expert: LocalizedCopy.text("Per-fan or curve targets. Advanced only.")
        }
    }

    /// One-tap comfort cooling — set it once and MacFan keeps the chassis off
    /// the owner's lap automatically, across restarts. Backed by the failsafed
    /// Smart Boost engine.
    private var comfortCoolCard: some View {
        let on = model.keepCoolAtLaunch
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
                    .background((on ? tint : Color.white).opacity(on ? 0.18 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                    Capsule().fill(on ? tint.opacity(0.9) : Color.white.opacity(0.12)).frame(width: 38, height: 22)
                    Circle().fill(.white).frame(width: 17, height: 17).offset(x: on ? 8 : -8)
                }
            }
            .padding(10)
            .background(on ? tint.opacity(0.08) : Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(on ? tint.opacity(0.30) : Color.white.opacity(0.06), lineWidth: on ? 1 : 0.5) }
        }
        .buttonStyle(MacFanPressableStyle(pressedScale: 0.985))
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80), value: on)
        .accessibilityLabel(on ? LocalizedCopy.text("Keep my lap cool, on") : LocalizedCopy.text("Keep my lap cool, off"))
        .accessibilityHint(LocalizedCopy.format("Automatically ramps the fans at %@ and holds them for five minutes", settings.temperatureUnit.degreesWithUnit(80)))
    }

    private var comfortSubtitle: String {
        if model.keepCoolAtLaunch {
            return model.capability.canAttemptControl
                ? LocalizedCopy.format("On · fans ramp at %@, hold 5 min", settings.temperatureUnit.degreesWithUnit(80))
                : LocalizedCopy.text("Armed · starts when control is ready")
        }
        return LocalizedCopy.format("Ramps fans at %@, holds 5 min. Stays on across restarts.", settings.temperatureUnit.degreesWithUnit(80))
    }

    private var smartBoostCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(LocalizedCopy.text("Smart Boost")).macFanSectionLabel()
                Spacer()
                Text(model.smartBoostStatus == .inactive
                     ? settings.temperatureUnit.degreesWithUnit(model.smartBoostPolicy.triggerCelsius)
                     : model.smartBoostStatus.title.uppercased())
                    .macFanNumber(10, weight: .semibold)
                    .foregroundStyle(Color.macFanVioletLight)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.macFanViolet.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.macFanViolet.opacity(0.26), lineWidth: 1) }
            }
            HStack(spacing: 6) {
                ForEach([SmartBoostPolicy.comfort, .balanced, .quiet], id: \.triggerCelsius) { preset in
                    let selected = model.smartBoostPolicy == preset
                    Button(preset.presetName ?? "") {
                        model.smartBoostPolicy = preset
                    }
                    .buttonStyle(MacFanPressableStyle(pressedScale: 0.94))
                    .macFanCaption()
                    .foregroundStyle(selected ? Color.macFanPrimary : Color.macFanSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(selected ? Color.macFanBlue.opacity(0.18) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(selected ? Color.macFanBlue.opacity(0.32) : Color.white.opacity(0.06), lineWidth: selected ? 1 : 0.5) }
                }
            }
            .disabled(!model.capability.canAttemptControl)
            .padding(.top, 12)
            Slider(value: $model.smartBoostPolicy.triggerCelsius, in: 60...95, step: 1)
                .tint(.macFanBlue)
                .disabled(!model.capability.canAttemptControl)
                .padding(.top, 10)
            Text(model.capability.canAttemptControl
                 ? LocalizedCopy.format("Arms at %@, requests Max only while hot, then eases back to Auto %d min after it cools %@.", settings.temperatureUnit.degreesWithUnit(model.smartBoostPolicy.triggerCelsius), Int(model.smartBoostPolicy.cooldownHold / 60), settings.temperatureUnit.deltaWithUnit(model.smartBoostPolicy.cooldownDelta))
                 : LocalizedCopy.text("Control required for Smart Boost."))
                .macFanCallout()
                .lineSpacing(2)
                .foregroundStyle(Color.macFanSecondary)
                .padding(.top, 10)
        }
        .opacity(model.capability.canAttemptControl ? 1 : 0.55)
        .padding(MacFanMetrics.cardPaddingS)
        .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 0.5) }
    }

    @ViewBuilder
    private var manualTuningSection: some View {
        if !model.capability.canAttemptControl {
            Text(LocalizedCopy.text("Per-fan controls stay unavailable while the helper is missing or another controller is active."))
                .macFanCallout()
                .foregroundStyle(Color.macFanMuted)
        } else if model.isExpertUnlocked {
            VStack(alignment: .leading, spacing: 10) {
                Text(LocalizedCopy.text("Manual tuning")).macFanSectionLabel()
                fanSelectionStrip
                expertControls
            }
            .padding(MacFanMetrics.cardPaddingS)
            .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous).stroke(Color.macFanAmber.opacity(0.18), lineWidth: 0.75) }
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
                    LinearGradient(colors: [.macFanAmber.opacity(0.115), .macFanAmber.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous)
                )
                .overlay { RoundedRectangle(cornerRadius: MacFanMetrics.radius, style: .continuous).stroke(Color.macFanAmber.opacity(0.26), lineWidth: 1) }
            }
            .buttonStyle(MacFanPressableStyle())
        }
    }

    @ViewBuilder
    private var expertControls: some View {
        if model.snapshot.fans.isEmpty {
            Text(LocalizedCopy.text("Fan telemetry is required before targets can be edited."))
                .macFanCallout()
                .foregroundStyle(Color.macFanSecondary)
        } else {
            let fan = model.snapshot.fans.first(where: { $0.id == selectedFanID }) ?? model.snapshot.fans[0]
            fanControlCard(for: fan)
            Text(LocalizedCopy.text("Apply keeps every other fan at its current safe target."))
                .macFanCaption()
                .foregroundStyle(Color.macFanMuted)
            Toggle(LocalizedCopy.text("Use temperature curve"), isOn: $model.expertUsesCurve)
                .macFanLabel(tracking: 0.6)
                .tint(.macFanAmber)
            if model.expertUsesCurve { expertCurveSummary }
            Button { model.activate(.expert) } label: {
                HStack {
                    Image(systemName: model.expertUsesCurve ? "point.topleft.down.to.point.bottomright.curvepath" : "fanblades.fill")
                    Text(model.expertUsesCurve ? LocalizedCopy.text("Apply temperature curve") : LocalizedCopy.text("Apply manual speeds"))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .macFanLabel(tracking: 0.4)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(MacFanPressableStyle(pressedScale: 0.98))
            .foregroundStyle(Color.macFanCanvas)
            .background(Color.macFanAmber, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityIdentifier("apply-manual-speeds")
        }
    }

    private var fanSelectionStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedCopy.text("Tune one fan"))
                .macFanCaption()
                .foregroundStyle(Color.macFanSecondary)
            HStack(spacing: 5) {
                ForEach(model.snapshot.fans) { fan in
                    let selected = (selectedFanID ?? model.snapshot.fans.first?.id) == fan.id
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
                        .background(selected ? Color.macFanAmber.opacity(0.16) : Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(selected ? Color.macFanAmber.opacity(0.42) : Color.white.opacity(0.07), lineWidth: selected ? 1 : 0.5) }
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
                Text("\(Int((model.expertRPM[fan.id] ?? fan.actualRPM).rounded())) RPM")
                    .macFanNumber(11, weight: .bold)
                    .foregroundStyle(Color.macFanAmberLight)
            }
            Slider(
                value: Binding(
                    get: { model.expertRPM[fan.id] ?? max(fan.minimumRPM, fan.actualRPM) },
                    set: { model.expertRPM[fan.id] = min(max($0, fan.minimumRPM), fan.maximumRPM) }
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
                    ManualPresetButton(title: fraction == 1 ? "Max" : "\(Int(fraction * 100))%") {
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
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: MacFanMetrics.radiusS, style: .continuous))
    }

    private func setExpertTarget(fan: FanReading, fraction: Double) {
        let value = fan.maximumRPM * fraction
        model.expertRPM[fan.id] = min(max(value, fan.minimumRPM), fan.maximumRPM)
    }

    @ViewBuilder
    private var expertCurveSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.snapshot.fans) { fan in
                if let curve = model.expertCurves[fan.id] {
                    DisclosureGroup(LocalizedCopy.format("%@ curve", fan.name)) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(curve.points.enumerated()), id: \.offset) { index, point in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(LocalizedCopy.format("%@  ·  %d RPM", settings.temperatureUnit.degreesWithUnit(point.temperature), Int(point.rpm.rounded())))
                                        .macFanNumber(11, weight: .regular)
                                        .foregroundStyle(Color.macFanSecondary)
                                    Slider(
                                        value: curveBinding(fan: fan, index: index, keyPath: \.temperature),
                                        in: 30...95,
                                        step: 1
                                    )
                                    .tint(.macFanViolet)
                                    .accessibilityLabel(LocalizedCopy.text("Curve temperature"))
                                    .accessibilityValue(settings.temperatureUnit.degreesWithUnit(point.temperature))
                                    Slider(
                                        value: curveBinding(fan: fan, index: index, keyPath: \.rpm),
                                        in: fan.minimumRPM...max(fan.minimumRPM + 1, fan.maximumRPM),
                                        step: 25
                                    )
                                    .tint(.macFanAmber)
                                    .accessibilityLabel(LocalizedCopy.text("Curve fan speed"))
                                    .accessibilityValue(LocalizedCopy.format("%d RPM", Int(point.rpm.rounded())))
                                }
                            }
                        }
                        .padding(.top, 5)
                    }
                    .macFanSubhead()
                    .tint(.macFanSecondary)
                }
            }
            Text(LocalizedCopy.format("The %@ point is always pinned to the reported maximum RPM.", settings.temperatureUnit.degreesWithUnit(95)))
                .macFanCaption()
                .foregroundStyle(Color.macFanMuted)
        }
        .padding(MacFanMetrics.spacingS)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: MacFanMetrics.radiusS, style: .continuous))
    }

    private func curveBinding(fan: FanReading, index: Int, keyPath: WritableKeyPath<FanCurvePoint, Double>) -> Binding<Double> {
        Binding(
            get: {
                guard let curve = model.expertCurves[fan.id], curve.points.indices.contains(index) else {
                    return keyPath == \.temperature ? 30 : fan.minimumRPM
                }
                return curve.points[index][keyPath: keyPath]
            },
            set: { value in
                guard var curve = model.expertCurves[fan.id], curve.points.indices.contains(index) else { return }
                curve.points[index][keyPath: keyPath] = value
                model.expertCurves[fan.id] = curve.validated(minimumRPM: fan.minimumRPM, maximumRPM: fan.maximumRPM)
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
                Image(systemName: mode.uiIcon)
                    .symbolEffect(.bounce, options: .nonRepeating, value: isActive && !reduceMotion)
                    .font(.system(size: 14, weight: .semibold))  // SF Symbol exception - tuned size for icon
                    .foregroundStyle(isActive ? accent : Color.macFanSecondary)
                    .frame(width: 34, height: 34)
                    .background(
                        isActive ? accent.opacity(0.20) : Color.white.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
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
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))  // SF Symbol exception - tuned size for icon
                        .foregroundStyle(accent)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.35).combined(with: .opacity))
                } else if !isEnabled {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))  // SF Symbol exception - tuned size for icon
                        .foregroundStyle(Color.macFanMuted)
                        .frame(width: 18, height: 18)
                } else {
                    Circle()
                        .stroke(Color.white.opacity(0.14), lineWidth: 1.5)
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
            .background(isActive ? Color.white.opacity(0.07) : Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isActive ? accent.opacity(0.28) : Color.white.opacity(0.055), lineWidth: isActive ? 1 : 0.5)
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
            .background(Color.macFanAmber.opacity(0.10), in: Capsule())
            .overlay { Capsule().stroke(Color.macFanAmber.opacity(0.24), lineWidth: 1) }
    }
}
