import Foundation
import Observation
import ServiceManagement

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english
    case french

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: LocalizedCopy.text("System")
        case .english: "English"
        case .french: "Français"
        }
    }

    var locale: Locale {
        switch self {
        case .system: .autoupdatingCurrent
        case .english: Locale(identifier: "en")
        case .french: Locale(identifier: "fr")
        }
    }
}

enum MenuBarFormat: String, CaseIterable, Identifiable, Sendable {
    case iconOnly
    case temperature
    case temperatureAndMode
    case temperatureAndRPM

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconOnly: LocalizedCopy.text("Icon only")
        case .temperature: LocalizedCopy.text("Temperature — 49°")
        case .temperatureAndMode: LocalizedCopy.text("Temperature and mode — 49° · Max")
        case .temperatureAndRPM: LocalizedCopy.text("Temperature and fan speed — 49° · 2100")
        }
    }
}

/// How the temperature history renders — the same series, three ways.
enum ThermalChartStyle: String, CaseIterable, Identifiable, Sendable {
    case line
    case area
    case ribbon

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .line: "chart.xyaxis.line"
        case .area: "chart.line.uptrend.xyaxis"
        case .ribbon: "waveform.path.ecg.rectangle"
        }
    }

    var title: String {
        switch self {
        case .line: LocalizedCopy.text("Line")
        case .area: LocalizedCopy.text("Area")
        case .ribbon: LocalizedCopy.text("Ribbon")
        }
    }
}

/// User preferences persisted in UserDefaults. Everything stays local.
@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var suppressLaunchAtLoginSync = false

    var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Keys.temperatureUnit) }
    }
    var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    var locale: Locale { language.locale }
    var menuBarFormat: MenuBarFormat {
        didSet { defaults.set(menuBarFormat.rawValue, forKey: Keys.menuBarFormat) }
    }
    /// Registration happens only when the user flips the toggle — never
    /// silently at launch.
    var launchAtLogin: Bool {
        didSet {
            guard !suppressLaunchAtLoginSync, oldValue != launchAtLogin else { return }
            let service = SMAppService.mainApp
            do {
                if launchAtLogin { try service.register() } else { try service.unregister() }
            } catch {
                suppressLaunchAtLoginSync = true
                launchAtLogin = service.status == .enabled
                suppressLaunchAtLoginSync = false
            }
        }
    }
    var showPopoverFanBank: Bool {
        didSet { defaults.set(showPopoverFanBank, forKey: Keys.showPopoverFanBank) }
    }
    var showPopoverTimeline: Bool {
        didSet { defaults.set(showPopoverTimeline, forKey: Keys.showPopoverTimeline) }
    }
    var showDashboardRPMChart: Bool {
        didSet { defaults.set(showDashboardRPMChart, forKey: Keys.showDashboardRPMChart) }
    }
    var showDashboardInlineInsights: Bool {
        didSet { defaults.set(showDashboardInlineInsights, forKey: Keys.showDashboardInlineInsights) }
    }
    var showDashboardLiveModules: Bool {
        didSet { defaults.set(showDashboardLiveModules, forKey: Keys.showDashboardLiveModules) }
    }
    var showDashboardSupportingAnalytics: Bool {
        didSet { defaults.set(showDashboardSupportingAnalytics, forKey: Keys.showDashboardSupportingAnalytics) }
    }
    var thermalChartStyle: ThermalChartStyle {
        didSet { defaults.set(thermalChartStyle.rawValue, forKey: Keys.thermalChartStyle) }
    }
    var alertsEnabled: Bool {
        didSet { defaults.set(alertsEnabled, forKey: Keys.alertsEnabled) }
    }
    var alertThresholdCelsius: Double {
        didSet { defaults.set(alertThresholdCelsius, forKey: Keys.alertThreshold) }
    }
    /// SMC keys the user starred on the Sensors page.
    var pinnedSensorKeys: Set<String> {
        didSet { defaults.set(Array(pinnedSensorKeys).sorted(), forKey: Keys.pinnedSensorKeys) }
    }

    func togglePinned(_ key: String) {
        if pinnedSensorKeys.contains(key) {
            pinnedSensorKeys.remove(key)
        } else if pinnedSensorKeys.count < 2 {
            pinnedSensorKeys.insert(key)
        }
    }

    /// Start each UI run with the shipping layout. Launch arguments (including
    /// language) still win, while edits stay outside the user's preferences.
    static func uiFixture() -> AppSettings {
        let suite = "local.macfan.ui-fixture"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AppSettings(defaults: defaults, readsLoginItemStatus: false)
    }

    init(defaults: UserDefaults = .standard, readsLoginItemStatus: Bool = true) {
        self.defaults = defaults
        temperatureUnit = defaults.string(forKey: Keys.temperatureUnit).flatMap(TemperatureUnit.init) ?? .celsius
        language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init) ?? .system
        menuBarFormat = defaults.string(forKey: Keys.menuBarFormat).flatMap(MenuBarFormat.init) ?? .temperatureAndMode
        launchAtLogin = readsLoginItemStatus && SMAppService.mainApp.status == .enabled
        showPopoverFanBank = defaults.object(forKey: Keys.showPopoverFanBank) as? Bool ?? true
        showPopoverTimeline = defaults.object(forKey: Keys.showPopoverTimeline) as? Bool ?? false
        showDashboardRPMChart = defaults.object(forKey: Keys.showDashboardRPMChart) as? Bool ?? true
        showDashboardInlineInsights = defaults.object(forKey: Keys.showDashboardInlineInsights) as? Bool ?? true
        showDashboardLiveModules = defaults.object(forKey: Keys.showDashboardLiveModules) as? Bool ?? true
        showDashboardSupportingAnalytics = defaults.object(forKey: Keys.showDashboardSupportingAnalytics) as? Bool ?? true
        thermalChartStyle = defaults.string(forKey: Keys.thermalChartStyle).flatMap(ThermalChartStyle.init) ?? .area
        alertsEnabled = defaults.bool(forKey: Keys.alertsEnabled)
        let threshold = defaults.double(forKey: Keys.alertThreshold)
        alertThresholdCelsius = threshold == 0 ? 85 : min(max(threshold, 70), 100)
        // Older builds allowed an unbounded comparison set. Migrate it to the
        // current two-sensor contract deterministically so the chart never
        // opens with an overloaded or order-dependent legend.
        pinnedSensorKeys = Set((defaults.stringArray(forKey: Keys.pinnedSensorKeys) ?? []).sorted().prefix(2))
    }

    private enum Keys {
        static let temperatureUnit = "macfan.temperatureUnit"
        static let language = "macfan.language"
        static let menuBarFormat = "macfan.menuBarFormat"
        static let showPopoverFanBank = "macfan.popover.fanBank"
        static let showPopoverTimeline = "macfan.popover.timeline"
        static let showDashboardRPMChart = "macfan.dashboard.rpmChart"
        static let showDashboardInlineInsights = "macfan.dashboard.inlineInsights"
        static let showDashboardLiveModules = "macfan.dashboard.liveModules"
        static let showDashboardSupportingAnalytics = "macfan.dashboard.supportingAnalytics"
        static let thermalChartStyle = "macfan.dashboard.thermalChartStyle"
        static let alertsEnabled = "macfan.alerts.enabled"
        static let pinnedSensorKeys = "macfan.sensors.pinned"
        static let alertThreshold = "macfan.alerts.thresholdCelsius"
    }
}
