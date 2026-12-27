import SwiftUI

/// The first page, read top to bottom: the verdict, the live readings, what
/// changed, then heat over time.
struct NowPage: View {
    let live: SystemUsageViewModel
    @Binding var selection: DashboardSelection
    let onShowMachine: () -> Void
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        DashboardHero(live: live)
        OverviewContextStrip(live: live)
            .padding(.bottom, MacFanMetrics.spacingS)

        if selection.liveModule == nil {
            OverviewStatRow(
                history: thermal.history,
                fans: thermal.snapshot.fans,
                mode: control.activeMode,
                rangeTitle: thermal.selectedRange.title,
                temperatureUnit: settings.temperatureUnit,
                thresholdCelsius: control.smartBoostPolicy.triggerCelsius,
                onSelect: revealDetail,
                onShowMachine: onShowMachine
            )
            .equatable()
        }

        if settings.showDashboardLiveModules {
            if let module = selection.liveModule {
                LiveModuleDetailPage(
                    module: module,
                    live: live,
                    onClose: { selection.liveModule = nil }
                )
                .transition(reduceMotion ? .identity : .opacity)
            } else {
                OverviewModules(live: live, onSelectModule: { module in
                    selection.liveModule = module
                    MacFanHaptics.tick()
                })
            }
        }

        if settings.showDashboardInlineInsights && selection.liveModule == nil {
            InlineOverviewInsights(
                history: thermal.history,
                thresholdCelsius: control.smartBoostPolicy.triggerCelsius,
                hardwareMaximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max() ?? 0,
                temperatureUnit: settings.temperatureUnit,
                onSelect: { selection.sample = $0 }
            )
            .equatable()
        }

        LazyVStack(alignment: .leading, spacing: MacFanMetrics.spacing) {
            DashboardHistoryCharts(
                history: thermal.history,
                range: thermal.selectedRange,
                hardwareMaximumRPM: thermal.snapshot.fans.map(\.maximumRPM).max() ?? 0,
                temperatureUnit: settings.temperatureUnit,
                smartBoostThresholdCelsius: control.smartBoostPolicy.triggerCelsius,
                showsRPMChart: settings.showDashboardRPMChart,
                thermalChartStyle: settings.thermalChartStyle,
                onSelectStyle: { settings.thermalChartStyle = $0 },
                inspectedSample: $selection.sample
            )
            .equatable()

            if settings.showDashboardSupportingAnalytics {
                Rectangle()
                    .fill(Color.macFanTint(0.05))
                    .frame(height: 1)
                    .padding(.top, 12)
                Text(LocalizedCopy.text("Details")).macFanSectionLabel()
                SupportingAnalyticsRow(history: thermal.history, range: thermal.selectedRange)
                    .equatable()
            }
        }
    }

    private func revealDetail(_ detail: DashboardDetail) {
        selection.insight = nil
        selection.detail = detail
        guard case .peak(let timestamp) = detail else { return }
        selection.sample = thermal.history.min {
            abs($0.timestamp.timeIntervalSince(timestamp)) < abs($1.timestamp.timeIntervalSince(timestamp))
        }
    }
}
