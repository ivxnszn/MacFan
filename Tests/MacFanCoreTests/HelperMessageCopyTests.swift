import XCTest
@testable import MacFanCore

final class HelperMessageCopyTests: XCTestCase {
    private var previousLanguage: String?
    private var previousUnit: String?

    override func setUp() {
        super.setUp()
        previousLanguage = UserDefaults.standard.string(forKey: "macfan.language")
        previousUnit = UserDefaults.standard.string(forKey: "macfan.temperatureUnit")
        UserDefaults.standard.set("english", forKey: "macfan.language")
        UserDefaults.standard.set("celsius", forKey: "macfan.temperatureUnit")
    }

    override func tearDown() {
        if let previousLanguage {
            UserDefaults.standard.set(previousLanguage, forKey: "macfan.language")
        } else {
            UserDefaults.standard.removeObject(forKey: "macfan.language")
        }
        if let previousUnit {
            UserDefaults.standard.set(previousUnit, forKey: "macfan.temperatureUnit")
        } else {
            UserDefaults.standard.removeObject(forKey: "macfan.temperatureUnit")
        }
        super.tearDown()
    }

    func testKnownHelperRepliesDropPreflightJargon() {
        XCTAssertEqual(
            HelperMessageCopy.localized("Run the one-time hardware preflight first."),
            "Run the one-time hardware check first."
        )
        XCTAssertEqual(
            HelperMessageCopy.localized("Ready for one-time hardware preflight."),
            "Ready for the one-time hardware check."
        )
    }

    func testHotMacReplyUsesTheSelectedUnit() {
        UserDefaults.standard.set("fahrenheit", forKey: "macfan.temperatureUnit")
        XCTAssertEqual(
            HelperMessageCopy.localized("The Mac is 93°C. Use Max until it cools below 92°C."),
            "The Mac is 199°F. Use Max until it cools below 198°F."
        )
        XCTAssertEqual(
            HelperMessageCopy.localized("Preflight is disabled while the Mac is hot (85°C)."),
            "The hardware check stays off while the Mac is hot (185°F)."
        )
    }

    func testUnknownHelperReplyStaysUnchanged() {
        XCTAssertEqual(HelperMessageCopy.localized("custom helper detail"), "custom helper detail")
    }
}
