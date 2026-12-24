import XCTest
@testable import MacFanCore

final class IslandSecretsTests: XCTestCase {
    func testElevenElevenUsesLocalClockOnly() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let hit = Date(timeIntervalSince1970: 1_800_000_000) // not 11:11
        XCTAssertFalse(IslandSecrets.isElevenEleven(hit, calendar: calendar))
        let components = DateComponents(calendar: calendar, timeZone: calendar.timeZone, year: 2026, month: 12, day: 25, hour: 11, minute: 11)
        XCTAssertTrue(IslandSecrets.isElevenEleven(components.date!, calendar: calendar))
    }

    func testKeyboardCodeAndMoodCycle() {
        XCTAssertTrue(IslandSecrets.matchesKeyboardCode("xxVolcano"))
        XCTAssertFalse(IslandSecrets.matchesKeyboardCode("volcan"))
        XCTAssertEqual(IslandSecrets.nextMood(2), 0)
        var buffer = "xxVolcano"
        XCTAssertTrue(IslandSecrets.consumeKeyboardCode(&buffer))
        XCTAssertEqual(buffer, "")
        XCTAssertFalse(IslandSecrets.consumeKeyboardCode(&buffer))
    }
}
