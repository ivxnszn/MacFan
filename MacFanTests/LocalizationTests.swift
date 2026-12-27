import XCTest
@testable import MacFan

final class LocalizationTests: XCTestCase {
    func testStringCatalogCoversFrenchAndEnglishTabs() throws {
        let data = try Data(contentsOf: catalogSourceURL())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: Any])
        for key in ["Now", "History", "Machine", "Dashboard", "Language"] {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            XCTAssertNotNil(localizations["en"], key)
            XCTAssertNotNil(localizations["fr"], key)
        }
        let now = try XCTUnwrap(((strings["Now"] as? [String: Any])?["localizations"] as? [String: Any])?["fr"] as? [String: Any])
        let unit = try XCTUnwrap(now["stringUnit"] as? [String: Any])
        XCTAssertEqual(unit["value"] as? String, "Maintenant")
        let history = try XCTUnwrap(((strings["History"] as? [String: Any])?["localizations"] as? [String: Any])?["fr"] as? [String: Any])
        XCTAssertEqual((history["stringUnit"] as? [String: Any])?["value"] as? String, "Historique")
    }

    func testInAppFrenchLookupUsesTheFrenchCatalog() {
        let previous = UserDefaults.standard.string(forKey: "macfan.language")
        UserDefaults.standard.set("french", forKey: "macfan.language")
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: "macfan.language")
            } else {
                UserDefaults.standard.removeObject(forKey: "macfan.language")
            }
        }
        XCTAssertEqual(LocalizedCopy.text("Now"), "Maintenant")
        XCTAssertEqual(LocalizedCopy.text("History"), "Historique")
        XCTAssertEqual(LocalizedCopy.text("Manual"), "Manuel")
        XCTAssertEqual(LocalizedCopy.text("Processor Load"), "Charge processeur")
        XCTAssertEqual(LocalizedCopy.text("Reading only"), "Lecture seule")
        XCTAssertEqual(LocalizedCopy.text("Recent builds"), "Builds récents")
        XCTAssertEqual(LocalizedCopy.text("General"), "Général")
        XCTAssertEqual(
            LocalizedCopy.text("Every fan returns to Auto when MacFan quits or loses its connection."),
            "Chaque ventilateur revient en Auto si MacFan se ferme ou perd sa connexion."
        )
        XCTAssertEqual(LocalizedCopy.format("%d cores active", 8), "8 cœurs actifs")
        XCTAssertEqual(Readout.percent(78.4), "78\u{00A0}%")
        XCTAssertEqual(
            LocalizedCopy.format("%d%% of the day", 17),
            "17\u{00A0}% de la journée"
        )
    }

    func testEveryCatalogEntryHasEnglishAndFrench() throws {
        let data = try Data(contentsOf: catalogSourceURL())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: Any])
        XCTAssertGreaterThan(strings.count, 200)
        for (key, raw) in strings {
            let entry = try XCTUnwrap(raw as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            XCTAssertNotNil(localizations["en"], key)
            XCTAssertNotNil(localizations["fr"], key)
        }
    }

    private func catalogSourceURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("MacFan/Resources/Localizable.xcstrings")
    }
}
