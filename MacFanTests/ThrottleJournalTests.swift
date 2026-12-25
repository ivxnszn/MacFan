import XCTest
@testable import MacFan

@MainActor
final class ThrottleJournalTests: XCTestCase {
    func testJournalSlowdownOnlyIncreasesAcrossSamples() {
        let journal = ThrottleJournal(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("macfan-throttle-\(UUID().uuidString).json"))
        let start = Date(timeIntervalSince1970: 1_000)
        journal.observe(thermalStateRaw: 2, at: start)
        journal.observe(thermalStateRaw: 2, at: start.addingTimeInterval(12))
        XCTAssertEqual(journal.observedSlowdownSeconds, 12, accuracy: 0.001)
        journal.observe(thermalStateRaw: 0, at: start.addingTimeInterval(15))
        XCTAssertEqual(journal.observedSlowdownSeconds, 15, accuracy: 0.001)
    }
}
