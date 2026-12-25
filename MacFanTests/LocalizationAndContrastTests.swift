import XCTest
@testable import MacFan

final class LocalizationAndContrastTests: XCTestCase {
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
        XCTAssertEqual((history["stringUnit"] as? [String: Any])?["value"] as? String, "Histoire")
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
        XCTAssertEqual(LocalizedCopy.text("History"), "Histoire")
        XCTAssertEqual(LocalizedCopy.text("Manual"), "Manuel")
        XCTAssertEqual(LocalizedCopy.text("Processor Load"), "Charge processeur")
        XCTAssertEqual(LocalizedCopy.text("Helper unavailable"), "Service indisponible")
        XCTAssertEqual(LocalizedCopy.text("Below threshold"), "Sous le seuil")
        XCTAssertEqual(LocalizedCopy.text("General"), "Général")
        XCTAssertEqual(
            LocalizedCopy.text("Current control capability. Ready means fan changes are verified. Not checked yet means Max, Smart, Manual, or Cool Burst can run the hardware check."),
            "Capacité de contrôle actuelle. Prêt signifie que les changements de ventilateurs sont vérifiés. Pas encore vérifié signifie que Max, Smart, Manuel ou Cool Burst peuvent lancer le contrôle matériel."
        )
        XCTAssertEqual(LocalizedCopy.format("%d sensors", 3), "3 capteurs")
        XCTAssertEqual(LocalizedCopy.format("%d cores active", 8), "8 cœurs actifs")
        XCTAssertEqual(
            LocalizedCopy.format("Fans reached 90%% max within %@ of heat", "12 s"),
            "Les ventilateurs ont atteint 90 % du maximum en 12 s après la chaleur"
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

    func testTextTokensMeetMinimumContrastOnCanvas() {
        let canvas = (0.035, 0.037, 0.047)
        let tokens: [(String, (Double, Double, Double))] = [
            ("primary", (0.953, 0.957, 0.973)),
            ("secondary", (0.650, 0.660, 0.704)),
            ("muted", (0.535, 0.548, 0.602)),
            ("mint", (0.282, 0.839, 0.659)),
            ("amber", (0.961, 0.651, 0.137)),
            ("coral", (1.0, 0.420, 0.361))
        ]
        for (name, color) in tokens {
            XCTAssertGreaterThanOrEqual(contrast(color, canvas), 4.5, name)
        }
    }

    private func catalogSourceURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("MacFan/Resources/Localizable.xcstrings")
    }

    private func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let lighter = max(luminance(a), luminance(b))
        let darker = min(luminance(a), luminance(b))
        return (lighter + 0.05) / (darker + 0.05)
    }

    private func luminance(_ color: (Double, Double, Double)) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.0) + 0.7152 * channel(color.1) + 0.0722 * channel(color.2)
    }
}
