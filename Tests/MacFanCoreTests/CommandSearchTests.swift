import XCTest
@testable import MacFanCore

final class CommandSearchTests: XCTestCase {
    private let commands = ["Max fans", "Smart fans", "Température en °F", "Open port 3000 mobile-app", "Mac page"]

    private func search(_ query: String) -> [String] { CommandSearch.rank(commands, for: query) { $0 } }

    func testAnEmptyQueryKeepsTheOrder() {
        XCTAssertEqual(search("  "), commands)
    }

    func testWordsMatchInAnyOrderCaseAndAccent() {
        XCTAssertEqual(search("TEMPERATURE"), ["Température en °F"])
        XCTAssertEqual(search("3000 op"), ["Open port 3000 mobile-app"])
        XCTAssertEqual(search("fans smart"), ["Smart fans"])
        XCTAssertEqual(search("ma"), ["Max fans", "Mac page", "Smart fans"], "the beginning of a word comes first")
    }

    func testAMissingWordRemovesTheCommand() {
        XCTAssertTrue(search("max nothing").isEmpty)
    }
}
