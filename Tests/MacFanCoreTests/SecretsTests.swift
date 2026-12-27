import XCTest
@testable import MacFanCore

final class SecretsTests: XCTestCase {
    func testElevenElevenUsesLocalClockOnly() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let hit = Date(timeIntervalSince1970: 1_800_000_000) // not 11:11
        XCTAssertFalse(Secrets.isElevenEleven(hit, calendar: calendar))
        let components = DateComponents(calendar: calendar, timeZone: calendar.timeZone, year: 2026, month: 12, day: 25, hour: 11, minute: 11)
        XCTAssertTrue(Secrets.isElevenEleven(components.date!, calendar: calendar))
    }

    func testKeyboardCodeFiresOncePerTyping() {
        XCTAssertTrue(Secrets.matchesKeyboardCode("xxSalamander"))
        XCTAssertFalse(Secrets.matchesKeyboardCode("salamande"))
        var buffer = "xxSalamander"
        XCTAssertTrue(Secrets.consumeKeyboardCode(&buffer))
        XCTAssertEqual(buffer, "")
        XCTAssertFalse(Secrets.consumeKeyboardCode(&buffer))
    }
}
