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
        XCTAssertTrue(app.staticTexts["dashboard-verdict"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["dashboard-temperature"].exists)
        XCTAssertTrue(app.staticTexts["control-status-title"].waitForExistence(timeout: 5))
        let maxButton = app.buttons["mode-max"]
        XCTAssertTrue(maxButton.exists)
        XCTAssertTrue(maxButton.isEnabled, "Max should be an explicit preflight attempt, not a dead control")
        let manualButton = app.buttons["mode-expert"]
        XCTAssertTrue(manualButton.exists)
        XCTAssertTrue(manualButton.isEnabled, "Expert should open its unlock confirmation")
        XCTAssertTrue([XCUIApplication.State.runningForeground, .runningBackground].contains(app.state))
        capture(app, "MacFan dashboard")
        // Manual asks before it replaces macOS, and asking changes nothing.
        app.activate()
        manualButton.click()
        let keep = app.windows.buttons["Keep protected"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 3), "Manual must ask first")
        keep.click()
        XCTAssertTrue(app.buttons["mode-system"].isSelected)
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

    /// Four pages in one window that never changes its size, and Escape that
    /// closes one thing at a time.
    func testEveryPageAndTheWayBack() {
        let app = launchApp(scenario: "build")
        let window = app.windows.firstMatch, verdict = app.staticTexts["dashboard-verdict"]
        XCTAssertTrue(verdict.waitForExistence(timeout: 5))
        app.activate()
        let frame = window.frame
        XCTAssertTrue(app.buttons["now-vitals"].isHittable)
        XCTAssertTrue(app.buttons["now-project-mobile-app"].waitForExistence(timeout: 5))
        capture(window, "now")

        app.buttons["dashboard-tab-History"].click()
        let month = app.buttons["history-range-month"]
        XCTAssertTrue(month.waitForExistence(timeout: 4))
        XCTAssertTrue(month.isHittable, "A page must open at its top")
        month.click()
        XCTAssertTrue(month.isSelected)
        let map = app.descendants(matching: .any)["history-map"], page = app.scrollViews["dashboard-page"]
        reveal(map, in: page)
        // Two weeks ago, in the middle of the working day.
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5)).click()
        XCTAssertTrue(app.buttons["panorama-live"].waitForExistence(timeout: 3), "A day opens on its hottest moment")
        capture(window, "history-day")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["panorama-live"].waitForNonExistence(timeout: 3))

        app.buttons["dashboard-tab-Projects"].click()
        XCTAssertTrue(app.descendants(matching: .any)["coder-project-mobile-app"].waitForExistence(timeout: 4))
        // The tool ships inside the app, so the connection command must work.
        reveal(app.buttons["coder-copy-agent-command"], in: page)
        app.buttons["coder-port-stop-3000"].click()
        let keep = app.windows.buttons["Keep running"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 3), "Stopping a server must ask first")
        keep.click()

        app.buttons["dashboard-tab-Mac"].click()
        let search = app.textFields["sensors-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertTrue(search.isHittable, "A page must open at its top")
        XCTAssertTrue(app.buttons["coder-add-mac"].isHittable)
        app.buttons["sensor-TC0P"].click()
        XCTAssertTrue(app.buttons["sensor-compare"].waitForExistence(timeout: 3))
        XCTAssertEqual(window.frame, frame, "Details must open inside the window")
        capture(window, "mac-sensor")

        for _ in 0..<2 { app.typeKey(.escape, modifierFlags: []) }
        XCTAssertTrue(app.buttons["dashboard-tab-Now"].isSelected, "Escape should lead back to the first page")
        app.terminate()
    }

    func testThePaletteFindsAPageAndAMode() {
        let app = launchApp(scenario: "manual")
        XCTAssertTrue(app.staticTexts["dashboard-verdict"].waitForExistence(timeout: 5))
        app.activate()
        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(app.textFields["palette-search"].waitForExistence(timeout: 3))
        app.typeText("proj")
        capture(app.windows.firstMatch, "palette")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["dashboard-tab-Projects"].isSelected)
        app.typeKey("k", modifierFlags: .command)
        app.typeText("max")
        app.typeKey(.return, modifierFlags: [])
        let isMax = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: app.buttons["mode-max"])
        XCTAssertEqual(XCTWaiter.wait(for: [isMax], timeout: 4), .completed, "Max should be on once the hardware confirmed it")
        app.terminate()
    }

    /// The settings of Smart and Manual open above the dock and close again.
    func testSmartAndManualOpenWhatTheyCanBeTold() {
        for style in ["horizon", "pocket"] {
            let app = launchApp(scenario: "manual", style: style)
            XCTAssertTrue(app.staticTexts["dashboard-verdict"].waitForExistence(timeout: 5))
            app.activate()
            app.buttons["mode-smartBoost"].click()
            let quiet = app.buttons["smart-preset-90"]
            XCTAssertTrue(quiet.waitForExistence(timeout: 3))
            press(quiet, in: app)
            capture(app.windows.firstMatch, "smart-panel-\(style)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(quiet.waitForNonExistence(timeout: 3))
            app.buttons["mode-expert"].click()
            if app.buttons["Unlock Manual"].waitForExistence(timeout: 2) { app.buttons["Unlock Manual"].click() }
            let curve = app.buttons["manual-curve"]
            XCTAssertTrue(curve.waitForExistence(timeout: 3))
            press(curve, in: app)
            let points = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Curve point"))
            XCTAssertGreaterThanOrEqual(points.count, 4, "\(style): the curve has nothing to drag")
            capture(app.windows.firstMatch, "manual-panel-\(style)")
            app.terminate()
        }
    }

    /// Clicks the place where a choice is drawn. That it is chosen afterwards is
    /// the proof that nothing covers it, whatever accessibility says of a panel
    /// that lies over a page that scrolls.
    private func press(_ choice: XCUIElement, in app: XCUIApplication, line: UInt = #line) {
        let isReported = choice.isHittable
        choice.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        let isChosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: choice)
        XCTAssertEqual(XCTWaiter.wait(for: [isChosen], timeout: 3), .completed, "A click does not reach \(choice) (hittable: \(isReported))\n\(app.debugDescription)", line: line)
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
                XCTAssertLessThanOrEqual(fan.frame.maxY, app.buttons["popover-settings"].frame.minY, "\(style) \(scenario): a fan is hidden under the footer")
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
            XCTAssertEqual(verdict.value as? String ?? verdict.label, scenario == "hot" ? "Ça chauffe." : "Ralenti par macOS.")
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

    func testHorizonWindowInEveryState() { checkWindow("horizon") }
    func testPaperWindowInEveryState() { checkWindow("paper") }
    func testPocketWindowInEveryState() { checkWindow("pocket") }
    func testLinesWindowInEveryState() { checkWindow("lines") }

    /// The window gets what the popover gets: each page in each state, with the
    /// fans always in reach and nothing past the edges.
    private func checkWindow(_ style: String) {
        for scenario in ["idle", "build", "hot", "throttled", "silent", "fanless"] {
            let app = launchApp(scenario: scenario, style: style)
            let window = app.windows.firstMatch
            XCTAssertTrue(app.staticTexts["dashboard-verdict"].waitForExistence(timeout: 5), "\(style) \(scenario)")
            app.activate()
            let frame = window.frame
            for (tab, block) in [("Now", "now-vitals"), ("History", "history-range-month"), ("Projects", "coder-copy-agent-command"), ("Mac", "coder-add-mac")] {
                let name = "\(style) \(scenario) \(tab)", button = app.buttons["dashboard-tab-\(tab)"]
                button.click()
                XCTAssertTrue(button.isSelected, name)
                let content = app.descendants(matching: .any)[block]
                XCTAssertTrue(content.waitForExistence(timeout: 4), "\(name): \(block) is missing")
                XCTAssertGreaterThanOrEqual(content.frame.minX, frame.minX + 12, "\(name): \(block) touches the left edge")
                XCTAssertLessThanOrEqual(content.frame.maxX, frame.maxX - 12, "\(name): \(block) touches the right edge")
                XCTAssertTrue(app.staticTexts["dashboard-temperature"].exists, "\(name): no temperature")
                XCTAssertEqual(app.buttons["mode-max"].exists, scenario != "fanless", name)
                if scenario != "fanless" {
                    XCTAssertTrue(app.buttons["mode-system"].isHittable, "\(name): Auto must always be in reach")
                    XCTAssertTrue(frame.contains(app.buttons["mode-expert"].frame), "\(name): a mode left the window")
                }
                XCTAssertEqual(window.frame, frame, "\(name): the window changed its size")
                _ = app.staticTexts["never"].waitForExistence(timeout: 0.6)
                capture(window, "window-\(style)-\(scenario)-\(tab.lowercased())")
            }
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
            for tab in ["Now", "History", "Projects", "Mac"] {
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
            XCTAssertTrue(app.staticTexts["dashboard-verdict"].waitForExistence(timeout: 5))
            app.activate()
            for tab in ["Now", "History", "Projects", "Mac"] {
                app.buttons["dashboard-tab-\(tab)"].tap()
                _ = app.staticTexts["never"].waitForExistence(timeout: 1.5)
                capture(app.windows.firstMatch, "dashboard-\(tab.lowercased())-\(language)")
                let page = app.scrollViews["dashboard-page"]
                page.scroll(byDeltaX: 0, deltaY: -620)
                _ = app.staticTexts["never"].waitForExistence(timeout: 0.5)
                capture(app.windows.firstMatch, "dashboard-\(tab.lowercased())-\(language)-2")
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
