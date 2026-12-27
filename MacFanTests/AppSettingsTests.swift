import XCTest
@testable import MacFan

@MainActor
final class AppSettingsTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "macfan-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testDefaultsAreSensible() {
        let settings = AppSettings(defaults: makeDefaults(), readsLoginItemStatus: false)
        XCTAssertEqual(settings.temperatureUnit, .celsius)
        XCTAssertEqual(settings.menuBarFormat, .temperatureAndMode)
        XCTAssertFalse(settings.launchAtLogin)
        XCTAssertTrue(settings.showPopoverFanBank)
        XCTAssertFalse(settings.showPopoverTimeline)
        XCTAssertFalse(settings.alertsEnabled)
        XCTAssertEqual(settings.alertThresholdCelsius, 85)
        XCTAssertEqual(settings.language, .system)
    }

    func testPreferencesPersistAcrossInstances() {
        let defaults = makeDefaults()
        let first = AppSettings(defaults: defaults, readsLoginItemStatus: false)
        first.temperatureUnit = .fahrenheit
        first.menuBarFormat = .temperatureAndRPM
        first.showPopoverTimeline = true
        first.alertsEnabled = true
        first.alertThresholdCelsius = 90

        let second = AppSettings(defaults: defaults, readsLoginItemStatus: false)
        XCTAssertEqual(second.temperatureUnit, .fahrenheit)
        XCTAssertEqual(second.menuBarFormat, .temperatureAndRPM)
        XCTAssertTrue(second.showPopoverTimeline)
        XCTAssertTrue(second.alertsEnabled)
        XCTAssertEqual(second.alertThresholdCelsius, 90)
    }

    func testFixtureResetsHiddenModulesAndPopoverLayoutBetweenLaunches() {
        let first = AppSettings.uiFixture()
        first.showDashboardLiveModules = false
        first.showPopoverFanBank = false
        first.showPopoverTimeline = true
        let reopened = AppSettings.uiFixture()
        XCTAssertTrue(reopened.showDashboardLiveModules)
        XCTAssertTrue(reopened.showPopoverFanBank)
        XCTAssertFalse(reopened.showPopoverTimeline)
    }

    func testTemperatureUnitConversion() {
        XCTAssertEqual(TemperatureUnit.celsius.degrees(49.4), "49°")
        XCTAssertEqual(TemperatureUnit.fahrenheit.degrees(100), "212°")
        XCTAssertEqual(TemperatureUnit.fahrenheit.degreesWithUnit(0), "32°F")
    }
}
