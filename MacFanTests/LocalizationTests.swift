import XCTest
@testable import MacFan

final class LocalizationTests: XCTestCase {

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
        XCTAssertEqual(LocalizedCopy.text("Reading only"), "Lecture seule")
        XCTAssertEqual(LocalizedCopy.text("Recent builds"), "Builds récents")
        XCTAssertEqual(LocalizedCopy.text("General"), "Général")
        XCTAssertEqual(
            LocalizedCopy.text("Every fan returns to Auto when MacFan quits or loses its connection."),
            "Chaque ventilateur revient en Auto si MacFan se ferme ou perd sa connexion."
        )
        XCTAssertEqual(LocalizedCopy.format("Load of the %d cores", 8), "Charge des 8 cœurs")
        XCTAssertEqual(Readout.percent(78.4), "78\u{00A0}%")
        XCTAssertEqual(
            LocalizedCopy.format("%@ uses %d%% of the power.", "mobile-app", 52),
            "mobile-app prend 52\u{00A0}% de la puissance."
        )
    }
}
