import XCTest

@MainActor
final class MacFanUITests: XCTestCase {
    private enum Surface { case dashboard, popover, settings }

    private func launchApp(_ surface: Surface = .dashboard, scenario: String = "", language: String = "english", style: String? = "horizon", unit: String = "celsius") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MACFAN_UI_TEST_MODE"] = "1"
        app.launchEnvironment["MACFAN_UI_TEST_SCENARIO"] = scenario
        switch surface {
        case .dashboard: break
        case .popover: app.launchEnvironment["MACFAN_UI_TEST_POPOVER"] = "1"
        case .settings: app.launchEnvironment["MACFAN_UI_TEST_SETTINGS"] = "1"
        }
        // UI assertions use the English source copy. The argument domain wins
        // over a French preference left on the machine.
        app.launchArguments += ["-macfan.language", language, "-macfan.temperatureUnit", unit]
        if let style { app.launchArguments += ["-macfan.style", style] }
        app.launch()
        return app
    }

    private func capture(_ element: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAppLaunchesWithoutAControlHelper() {
        let app = launchApp()
        XCTAssertTrue(app.staticTexts["dashboard-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["control-status-title"].waitForExistence(timeout: 5))
        let maxButton = app.buttons["mode-max"]
        XCTAssertTrue(maxButton.exists)
        XCTAssertTrue(maxButton.isEnabled, "Max should be an explicit preflight attempt, not a dead control")
        let manualButton = app.buttons["mode-expert"]
        XCTAssertTrue(manualButton.exists)
        XCTAssertTrue(manualButton.isEnabled, "Expert should open its unlock confirmation")
        XCTAssertTrue(app.buttons["history-range-day"].exists)
        XCTAssertTrue([XCUIApplication.State.runningForeground, .runningBackground].contains(app.state))
        capture(app, "MacFan dashboard")
        app.terminate()
    }

    func testPopoverKeepsPrimaryControlsAndBothFansAboveTheFold() {
        let app = launchApp(.popover)

        let window = app.windows["MacFan — Popover Preview"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        // A preceding UI test can leave Chrome frontmost even though the
        // accessory window exists. Activate the fixture before hit-testing.
        app.activate()
        let systemButton = app.buttons["popover-mode-system"]
        XCTAssertTrue(systemButton.waitForExistence(timeout: 2))
        XCTAssertTrue(systemButton.exists)
        XCTAssertTrue(app.buttons["popover-mode-max"].exists)
        XCTAssertTrue(app.buttons["popover-mode-max"].isEnabled)
        let leftFan = app.descendants(matching: .any)["popover-fan-0"]
        let rightFan = app.descendants(matching: .any)["popover-fan-1"]
        XCTAssertTrue(leftFan.waitForExistence(timeout: 2))
        XCTAssertTrue(rightFan.waitForExistence(timeout: 2))
        XCTAssertEqual(leftFan.label, "Left fan")
        XCTAssertTrue(app.staticTexts["popover-verdict"].exists)
        let dashboardButton = app.buttons["popover-dashboard"]
        XCTAssertTrue(dashboardButton.isHittable)
        XCTAssertTrue(window.frame.contains(dashboardButton.frame), "The footer must be inside the compact window")

        capture(app, "MacFan compact popover")
        app.terminate()
    }

    func testDashboardProgressiveDisclosureAndEveryTab() {
        let app = launchApp()
        XCTAssertTrue(app.staticTexts["dashboard-title"].waitForExistence(timeout: 5))

        let cpuDetail = app.buttons["overview-thermal-load"]
        XCTAssertTrue(cpuDetail.waitForExistence(timeout: 3))
        let window = app.windows.firstMatch
        let width = window.frame.width
        cpuDetail.tap()
        let recordedRange = app.staticTexts["Recorded range"]
        XCTAssertTrue(recordedRange.waitForExistence(timeout: 2))
        XCTAssertEqual(window.frame.width, width, "The inspector must open inside the window")
        let revealPeak = app.buttons["Reveal highest point"]
        XCTAssertTrue(revealPeak.waitForExistence(timeout: 2))
        revealPeak.tap()
        let inspectorDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: recordedRange
        )
        XCTAssertEqual(XCTWaiter.wait(for: [inspectorDismissed], timeout: 2), .completed,
                       "Revealing evidence should uncover the thermal chart")

        app.buttons["dashboard-tab-History"].tap()
        XCTAssertTrue(app.staticTexts["history-recap-title"].waitForExistence(timeout: 4))
        let peakInsight = app.buttons["insight-row-peak"]
        XCTAssertTrue(peakInsight.waitForExistence(timeout: 4))
        peakInsight.tap()
        XCTAssertTrue(app.staticTexts["Why this appears"].waitForExistence(timeout: 2))
        capture(app, "MacFan insights and evidence inspector")

        app.buttons["dashboard-tab-Machine"].tap()
        let search = app.textFields["sensors-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertTrue(search.isHittable, "A tab must open at its top")
        capture(app, "MacFan sensors")
        XCTAssertTrue(app.staticTexts["Session activity"].waitForExistence(timeout: 5))
        let page = app.scrollViews["dashboard-page"]
        let powerMetric = app.buttons["battery-metric-power"]
        reveal(powerMetric, in: page)
        powerMetric.click()
        XCTAssertTrue(app.staticTexts["Power flow"].waitForExistence(timeout: 2))
        let done = app.buttons["Done"]
        reveal(done, in: page)
        done.click()
        XCTAssertTrue(app.staticTexts["Power flow"].waitForNonExistence(timeout: 2))

        reveal(app.buttons["coder-add-mac"], in: page)
        // The tool ships inside the app, so the connection command must work.
        reveal(app.buttons["coder-copy-agent-command"], in: page)

        capture(app, "MacFan Battery and tab navigation")
        app.terminate()
    }

    func testEveryLiveMetricOpensItsOwnTrend() {
        let app = launchApp(scenario: "build")
        let page = app.scrollViews["dashboard-page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        app.activate()
        for module in ["processor", "memory", "network", "disk"] {
            let card = app.buttons["module-\(module)"]
            reveal(card, in: page)
            card.click()
            let back = app.buttons["live-module-back"]
            XCTAssertTrue(back.waitForExistence(timeout: 3), module)
            // The trend needs a few two-second samples.
            _ = app.staticTexts["never"].waitForExistence(timeout: module == "disk" ? 0.5 : 5)
            capture(app.windows.firstMatch, "live-\(module)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(card.waitForExistence(timeout: 3), "\(module): Escape should return to the cards")
        }
        app.terminate()
    }

    /// Scrolls down until the element can be clicked, as a person would.
    private func reveal(_ element: XCUIElement, in page: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) is missing", line: line)
        for _ in 0..<30 where !element.isHittable { page.scroll(byDeltaX: 0, deltaY: -120) }
        XCTAssertTrue(element.isHittable, "\(element) cannot be reached by scrolling", line: line)
    }

    // MARK: - Every state, for review

    func testHorizonPopoverInEveryState() { checkPopover("horizon") }
    func testPaperPopoverInEveryState() { checkPopover("paper") }
    func testPocketPopoverInEveryState() { checkPopover("pocket") }
    func testLinesPopoverInEveryState() { checkPopover("lines") }

    private func checkPopover(_ style: String) {
        for scenario in ["idle", "build", "hot", "throttled", "silent", "fanless"] {
            let app = launchApp(.popover, scenario: scenario, style: style)
            let window = app.windows["MacFan — Popover Preview"]
            XCTAssertTrue(window.waitForExistence(timeout: 5), scenario)
            app.activate()
            XCTAssertTrue(app.staticTexts["popover-verdict"].waitForExistence(timeout: 3), scenario)
            XCTAssertTrue(app.staticTexts["popover-temperature"].exists, "\(style) \(scenario): no temperature")
            XCTAssertTrue(app.buttons["popover-vitals"].exists, "\(style) \(scenario): no processor load")
            XCTAssertTrue(window.frame.contains(app.buttons["popover-settings"].frame), "\(style) \(scenario): the footer left the window")
            XCTAssertEqual(app.buttons["popover-mode-max"].exists, scenario != "fanless", "\(style) \(scenario)")
            // The first processor sample needs a moment.
            _ = app.staticTexts["never"].waitForExistence(timeout: 1)
            checkMargins(of: window, in: app, "\(style) \(scenario)")
            if scenario != "fanless" {
                let fan = app.descendants(matching: .any)["popover-fan-1"]
                XCTAssertLessThanOrEqual(fan.frame.maxY, window.scrollViews.firstMatch.frame.maxY, "\(style) \(scenario): a fan is hidden under the controls")
            }
            capture(window, "popover-\(style)-\(scenario)")
            app.terminate()
        }
    }

    /// A row that is too wide pushes the whole column towards both edges.
    private func checkMargins(of window: XCUIElement, in app: XCUIApplication, _ name: String) {
        for id in ["popover-vitals", "popover-ports"] {
            let block = app.descendants(matching: .any)[id].frame
            XCTAssertGreaterThanOrEqual(block.minX, window.frame.minX + 16, "\(name): \(id) touches the left edge")
            XCTAssertLessThanOrEqual(block.maxX, window.frame.maxX - 16, "\(name): \(id) touches the right edge")
        }
    }

    func testPopoverInFrench() {
        for (style, scenario) in [("horizon", "hot"), ("paper", "throttled"), ("pocket", "throttled"), ("lines", "hot"), ("horizon", "throttled")] {
            let app = launchApp(.popover, scenario: scenario, language: "french", style: style)
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 5))
            app.activate()
            let verdict = app.staticTexts["popover-verdict"]
            XCTAssertTrue(verdict.waitForExistence(timeout: 3))
            XCTAssertEqual(verdict.value as? String ?? verdict.label, scenario == "hot" ? "Ça chauffe." : "Bridé par macOS.")
            _ = app.staticTexts["never"].waitForExistence(timeout: 1)
            checkMargins(of: window, in: app, "\(style) \(scenario) in French")
            capture(window, "popover-\(style)-\(scenario)-fr")
            app.terminate()
        }
    }

    /// What only a verified helper makes possible: ten minutes of full speed,
    /// and a speed of the owner's own. In Fahrenheit, which has three digits.
    func testCoolingAndManualSpeedInEveryStyle() {
        for style in ["horizon", "paper", "pocket", "lines"] {
            let app = launchApp(.popover, scenario: "manual", style: style, unit: "fahrenheit")
            let window = app.windows["MacFan — Popover Preview"]
            XCTAssertTrue(window.waitForExistence(timeout: 5), style)
            app.activate()
            let cool = app.buttons["popover-cool-burst"], stop = app.buttons["popover-cool-burst-stop"]
            XCTAssertTrue(cool.waitForExistence(timeout: 5), style)
            cool.click()
            XCTAssertTrue(stop.waitForExistence(timeout: 3), "\(style): cooling did not start")
            checkMargins(of: window, in: app, "\(style) cooling")
            capture(window, "popover-\(style)-cooling")
            stop.click()
            XCTAssertTrue(cool.waitForExistence(timeout: 3), "\(style): cooling did not stop")

            let gauge = app.sliders["Fan speed"]
            XCTAssertTrue(gauge.waitForExistence(timeout: 3), "\(style): no gauge to drag")
            XCTAssertEqual(gauge.frame.height, 22, accuracy: 1, "\(style): the slider must match its visible track")
            gauge.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).click()
            let note = app.staticTexts["popover-control-status"]
            let isManual = NSPredicate(format: "label == %@ OR value == %@", "Your speed", "Your speed")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isManual, object: note)], timeout: 4), .completed,
                "\(style): \(note.label) \(note.value ?? "")"
            )
            capture(window, "popover-\(style)-manual")
            app.terminate()
        }
    }

    /// Three digits, the longest verdict and the smallest window at once.
    func testNarrowDashboardInEveryStyle() {
        for style in ["horizon", "paper", "pocket", "lines"] {
            let app = launchApp(scenario: "throttled", style: style, unit: "fahrenheit")
            let window = app.windows.firstMatch, verdict = app.staticTexts["dashboard-verdict"]
            XCTAssertTrue(verdict.waitForExistence(timeout: 5), style)
            app.activate()
            let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
            corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: -900, dy: 0)))
            _ = app.staticTexts["never"].waitForExistence(timeout: 1.5)
            XCTAssertLessThan(window.frame.width, 960, "\(style): the window did not shrink")
            XCTAssertGreaterThanOrEqual(window.frame.width, 900, "\(style): the window is too small for its content")
            XCTAssertLessThanOrEqual(verdict.frame.maxX, window.frame.maxX - 24, "\(style): the verdict leaves the page")
            capture(window, "dashboard-narrow-\(style)")
            app.terminate()
        }
    }

    /// The choice in Settings changes every window at once, without a restart.
    func testChoosingAStyleRepaintsTheWindow() {
        // Without the argument, which would win over what the test clicks.
        let app = launchApp(.settings, scenario: "hot", style: nil)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        app.activate()
        for style in ["paper", "pocket", "lines", "horizon"] {
            let card = app.buttons["settings-style-\(style)"]
            XCTAssertTrue(card.waitForExistence(timeout: 3), style)
            card.click()
            XCTAssertTrue(card.waitForExistence(timeout: 3), style)
            XCTAssertTrue(card.isSelected, "\(style) should be the chosen style")
            capture(window, "settings-\(style)")
        }
        app.terminate()
    }

    func testDashboardInTheOtherStyles() {
        for style in ["paper", "pocket", "lines"] {
            let app = launchApp(scenario: "hot", style: style)
            XCTAssertTrue(app.staticTexts["dashboard-verdict"].waitForExistence(timeout: 5), style)
            XCTAssertTrue(app.staticTexts["dashboard-temperature"].exists, style)
            app.activate()
            for tab in ["Now", "History", "Machine"] {
                app.buttons["dashboard-tab-\(tab)"].tap()
                _ = app.staticTexts["never"].waitForExistence(timeout: 1.5)
                capture(app.windows.firstMatch, "dashboard-\(tab.lowercased())-\(style)")
                app.scrollViews["dashboard-page"].scroll(byDeltaX: 0, deltaY: -620)
                _ = app.staticTexts["never"].waitForExistence(timeout: 0.5)
                capture(app.windows.firstMatch, "dashboard-\(tab.lowercased())-\(style)-2")
            }
            app.terminate()
        }
    }

    func testDashboardAndSettingsInEveryLanguage() {
        for (language, scenario) in [("english", "build"), ("french", "hot")] {
            let app = launchApp(scenario: scenario, language: language)
            XCTAssertTrue(app.staticTexts["dashboard-title"].waitForExistence(timeout: 5))
            app.activate()
            for tab in ["Now", "History", "Machine"] {
                app.buttons["dashboard-tab-\(tab)"].tap()
                _ = app.staticTexts["never"].waitForExistence(timeout: 1.5)
                capture(app.windows.firstMatch, "dashboard-\(tab.lowercased())-\(language)")
                let page = app.scrollViews["dashboard-page"]
                for part in 2...(tab == "Machine" ? 6 : 3) {
                    page.scroll(byDeltaX: 0, deltaY: -620)
                    _ = app.staticTexts["never"].waitForExistence(timeout: 0.5)
                    capture(app.windows.firstMatch, "dashboard-\(tab.lowercased())-\(language)-\(part)")
                }
            }
            app.terminate()

            let settings = launchApp(.settings, scenario: scenario, language: language)
            XCTAssertTrue(settings.windows.firstMatch.waitForExistence(timeout: 5))
            settings.activate()
            capture(settings.windows.firstMatch, "settings-\(language)")
            settings.terminate()
        }
    }
}
