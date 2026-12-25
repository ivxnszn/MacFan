import XCTest
@testable import MacFanCore

final class EvenGridRulesTests: XCTestCase {
    private func columns(_ count: Int, width: CGFloat) -> Int {
        EvenGridRules.columns(count: count, width: width, minimum: 200, spacing: 12)
    }

    func testFourCardsAreNeverThreeAndOne() {
        XCTAssertEqual(columns(4, width: 1_000), 4)
        XCTAssertEqual(columns(4, width: 700), 2)
        XCTAssertEqual(columns(4, width: 300), 1)
    }

    func testTwelveCoresFillTheirRows() {
        XCTAssertEqual(EvenGridRules.columns(count: 12, width: 640, minimum: 52, spacing: 6), 6)
        XCTAssertEqual(EvenGridRules.columns(count: 12, width: 1_000, minimum: 52, spacing: 6), 12)
    }

    func testEveryCardFitsAndNoRowIsEmpty() {
        for count in 1...24 {
            for width in stride(from: CGFloat(40), through: 1_600, by: 45) {
                let columns = columns(count, width: width)
                XCTAssertGreaterThanOrEqual(columns, 1)
                XCTAssertLessThanOrEqual(columns, count)
                if columns > 1 {
                    XCTAssertGreaterThanOrEqual((width - CGFloat(columns - 1) * 12) / CGFloat(columns), 200)
                }
            }
        }
    }

    func testAnEmptyGridIsHarmless() {
        XCTAssertEqual(columns(0, width: 500), 1)
    }
}
