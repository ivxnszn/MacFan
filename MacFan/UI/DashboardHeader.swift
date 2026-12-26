import SwiftUI

/// The title of the page, its tabs when the sidebar is hidden, and on Now what
/// the page shows and over how long.
struct DashboardHeader: View {
    let router: DashboardRouter
    let showsSidebar: Bool
    let onToggleSidebar: () -> Void
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace
    @Namespace private var tabNamespace

    private var selectedTab: DashboardTab { router.selectedTab }

    var body: some View {
        @Bindable var settings = settings
        HStack(alignment: .center, spacing: 12) {
            Button(action: onToggleSidebar) {
                Image(systemName: "sidebar.leading")
                    .macFanHeadline()
                    .foregroundStyle(Color.macFanSecondary)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.05), in: PixelRect(MacFanMetrics.radiusS))
                    .overlay { PixelRect(MacFanMetrics.radiusS).strokeBorder(Color.white.opacity(0.07), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .macFanHoverLift(scale: 1.08)
            .accessibilityIdentifier("dashboard-sidebar-toggle")
            .accessibilityLabel(showsSidebar ? LocalizedCopy.text("Hide the control sidebar") : LocalizedCopy.text("Show the control sidebar"))
            .padding(.trailing, 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(selectedTab.title)
                    .macFanTitle1()
                    .foregroundStyle(Color.macFanPrimary)
                    .accessibilityIdentifier("dashboard-title")
                HStack(spacing: MacFanMetrics.spacingS) {
                    LiveDot()
                    Text(selectedTab == .now ? thermal.snapshot.sourceStatus : selectedTab.subtitle)
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                }
            }
            Spacer(minLength: 12)
            if !showsSidebar {
                ViewThatFits(in: .horizontal) {
                    dashboardTabBar(showsTitles: true)
                    dashboardTabBar(showsTitles: false)
                }
            }
            Spacer()
            if selectedTab == .now {
                Menu {
                    Toggle(LocalizedCopy.text("Live sensors"), isOn: $settings.showDashboardLiveModules)
                    Toggle(LocalizedCopy.text("Inline insights"), isOn: $settings.showDashboardInlineInsights)
                    Toggle(LocalizedCopy.text("Fan response chart"), isOn: $settings.showDashboardRPMChart)
                    Toggle(LocalizedCopy.text("Supporting analytics"), isOn: $settings.showDashboardSupportingAnalytics)
                    Divider()
                    Button(LocalizedCopy.text("Reset dashboard")) {
                        settings.showDashboardLiveModules = true
                        settings.showDashboardRPMChart = true
                        settings.showDashboardInlineInsights = true
                        settings.showDashboardSupportingAnalytics = true
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .macFanCallout()
                        .foregroundStyle(Color.macFanSecondary)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.05), in: PixelRect(MacFanMetrics.radiusS))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(LocalizedCopy.text("Customize dashboard"))
                .accessibilityIdentifier("dashboard-customize")
                .accessibilityLabel(LocalizedCopy.text("Customize dashboard"))

                HStack(spacing: 3) {
                    ForEach(HistoryRange.allCases) { range in
                        Button(range.title) {
                            guard thermal.selectedRange != range else { return }
                            // Loading a new history window replaces thousands
                            // of chart points. Keep the control's press motion,
                            // but do not animate the entire chart hierarchy.
                            thermal.selectedRange = range
                        }
                            .buttonStyle(MacFanPressableStyle())
                            .macFanSubhead()
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(thermal.selectedRange == range ? Color.macFanPrimary : Color.macFanSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background {
                                if thermal.selectedRange == range {
                                    PixelRect(MacFanMetrics.radiusS)
                                        .fill(Color.white.opacity(0.10))
                                        .matchedGeometryEffect(id: "range-pill", in: pillNamespace)
                                }
                            }
                            .accessibilityIdentifier("history-range-\(range.rawValue)")
                    }
                }
                .padding(3)
                .background(Color.white.opacity(0.04), in: PixelRect(MacFanMetrics.radius))
                .overlay { PixelRect(MacFanMetrics.radius).strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
                // Scoped to this segmented control only: the pill glides on a
                // spring while the chart trees still swap instantly outside
                // this animation's subtree.
                .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: thermal.selectedRange)
                .padding(.leading, 8)
            }
        }
    }

    private func dashboardTabBar(showsTitles: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(DashboardTab.allCases) { tab in
                Button {
                    guard selectedTab != tab else { return }
                    router.selectedTab = tab
                    MacFanHaptics.tick()
                } label: {
                    HStack(spacing: showsTitles ? 6 : 0) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 11, weight: .medium))
                        if showsTitles {
                            Text(tab.title)
                                .macFanSubhead()
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(selectedTab == tab ? Color.macFanPrimary : Color.macFanSecondary)
                    .padding(.horizontal, showsTitles ? 11 : 9)
                    .frame(height: 30)
                    .background {
                        if selectedTab == tab {
                            PixelRect(MacFanMetrics.radiusS)
                                .fill(Color.white.opacity(0.095))
                                .matchedGeometryEffect(id: "dashboard-tab-\(showsTitles)", in: tabNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(MacFanPressableStyle(pressedScale: 0.97))
                .help(tab.title)
                .accessibilityIdentifier("dashboard-tab-\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
                .keyboardShortcut(tab == .now ? "1" : tab == .history ? "2" : "3", modifiers: .command)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.035), in: PixelRect(MacFanMetrics.radiusS))
        .overlay {
            PixelRect(MacFanMetrics.radiusS)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
        .animation(reduceMotion ? nil : MacFanMetrics.springSelection, value: selectedTab)
    }
}
