import SwiftUI

/// What the window points at. Everything but the sample is forgotten when the
/// tab changes: a finding opened in History can be shown on the chart of Now.
struct DashboardSelection {
    var sample: TelemetrySample?
    var detail: DashboardDetail?
    var insight: Insight?
    var liveModule: SensorModule?

    mutating func closeInspector() {
        detail = nil
        insight = nil
    }
}

/// The window: the sidebar, a header, one page and the inspector. Each part
/// reads its own live values, so a new reading redraws the parts that show it
/// and not the window.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Bindable var router: DashboardRouter
    @State private var selection = DashboardSelection()
    @State private var showExpertConfirmation = false
    @State private var showClearHistoryConfirmation = false
    @State private var isSidebarVisible = true
    /// Too narrow for the sidebar, the page and the inspector side by side.
    @State private var isNarrow = false

    private var showsSidebar: Bool { isSidebarVisible && !(isNarrow && selection.detail != nil) }
    /// History is built from recorded samples, so it needs no live counters.
    private var needsLiveUsage: Bool { thermal.isDashboardVisible && router.selectedTab != .history }

    var body: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                DashboardSidebar(
                    selectedTab: $router.selectedTab,
                    showExpertConfirmation: $showExpertConfirmation,
                    showClearHistoryConfirmation: $showClearHistoryConfirmation
                )
                // The sidebar carries status, quick actions, four modes,
                // fan telemetry and manual tuning. 276pt was too narrow
                // for that information density; 328pt keeps it compact
                // while restoring comfortable Apple-style text measure.
                .frame(width: 328)
                .background(Color.macFanSurface.opacity(0.94))
                Divider().overlay(Color.white.opacity(0.05))
            }
            VStack(spacing: 0) {
                DashboardHeader(router: router, showsSidebar: showsSidebar, onToggleSidebar: toggleSidebar)
                    .padding(.horizontal, MacFanMetrics.spacingL)
                    .frame(height: 72)
                Divider().overlay(Color.white.opacity(0.05))
                page
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.macFanCanvas)
        }
        // A fixed minimum: measured with the sidebar still open, the content
        // would push the window off a small screen when the inspector appears.
        .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        .background { MacFanBackdrop() }
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) { DashboardToast() }
        .task(id: needsLiveUsage) {
            guard needsLiveUsage else { return }
            await router.systemSession.run()
        }
        .onChange(of: router.selectedTab) { _, _ in
            selection.closeInspector()
            selection.liveModule = nil
        }
        .inspector(isPresented: Binding(
            get: { selection.detail != nil },
            set: { if !$0 { selection.closeInspector() } }
        )) {
            if let detail = selection.detail {
                DashboardInspector(
                    detail: detail,
                    insight: selection.insight,
                    evidenceSample: selection.sample,
                    onRevealInChart: { sample in
                        // The inspector would cover the chart it points at.
                        selection.closeInspector()
                        selection.sample = sample
                        router.selectedTab = .now
                    },
                    onClose: { selection.closeInspector() }
                )
                .inspectorColumnWidth(min: 280, ideal: 320, max: 380)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 1_180 } action: { isNarrow = $0 }
        .confirmationDialog(
            LocalizedCopy.text("Unlock Manual controls?"),
            isPresented: $showExpertConfirmation,
            titleVisibility: .visible
        ) {
            Button(LocalizedCopy.text("Unlock Manual"), role: .destructive) { model.unlockExpert() }
            Button(LocalizedCopy.text("Keep protected"), role: .cancel) { }
        } message: {
            Text(LocalizedCopy.text("Manual controls can replace macOS fan behavior. MacFan still clamps every target to the fan’s discovered hardware limits and requires a maximum-RPM top point."))
        }
        .confirmationDialog(
            LocalizedCopy.text("Clear all local history?"),
            isPresented: $showClearHistoryConfirmation,
            titleVisibility: .visible
        ) {
            Button(LocalizedCopy.text("Clear history"), role: .destructive) { model.clearHistory() }
            Button(LocalizedCopy.text("Keep history"), role: .cancel) { }
        } message: {
            Text(LocalizedCopy.text("This permanently removes MacFan’s local SQLite samples and rollups from this Mac."))
        }
    }

    private func toggleSidebar() {
        // Changing a 328pt column width in an animation forces every visible
        // chart to relayout on each frame. Commit the layout once; the button's
        // press feedback still acknowledges input.
        if isSidebarVisible, !showsSidebar {
            selection.closeInspector()
        } else {
            isSidebarVisible.toggle()
        }
        MacFanHaptics.tick()
    }

    private var page: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
                switch router.selectedTab {
                case .now:
                    NowPage(live: router.systemSession, selection: $selection)
                case .history:
                    InsightsView { insight, sample in
                        selection.insight = insight
                        selection.detail = .insight(insight.id)
                        if let sample { selection.sample = sample }
                    }
                case .machine:
                    SensorsView(session: model.sensorSession)
                    SystemUsageView(viewModel: router.systemSession)
                    BatteryView(viewModel: router.systemSession)
                    CoderDiagnosticsView(journal: model.throttleJournal, builds: model.buildReplay)
                }
            }
            .padding(.horizontal, MacFanMetrics.spacingL)
            .padding(.top, MacFanMetrics.spacing)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("dashboard-page")
        // A new tab starts at its top, and the hidden one is really gone:
        // nothing keeps redrawing it on every reading. Session models live
        // above this boundary, so what they accumulated survives.
        .id(router.selectedTab)
    }
}

/// Mode changes made from the sidebar deserve the same confirmation the
/// popover gives: a quiet capsule that floats up from the bottom.
private struct DashboardToast: View {
    @Environment(ControlLiveState.self) private var control
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = control.toast {
                Text(toast)
                    .macFanSubhead()
                    .foregroundStyle(Color.macFanPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.macFanRaised, in: PixelRect(4))
                    .overlay { PixelRect(4).strokeBorder(Color.macFanStroke, lineWidth: 1) }
                    .padding(.bottom, 18)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : MacFanMetrics.springStandard, value: control.toast)
    }
}
