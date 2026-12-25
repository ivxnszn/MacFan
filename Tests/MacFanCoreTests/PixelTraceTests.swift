import XCTest
@testable import MacFanCore

final class PixelTraceTests: XCTestCase {
    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    func testAOneSampleSpikeKeepsItsHeight() {
        let rects = PixelTrace.line([point(0, 80), point(50, 80), point(51, 11), point(52, 80), point(100, 80)])
        XCTAssertEqual(rects.map(\.minY).min(), 10)
        XCTAssertEqual(rects.map(\.maxY).max(), 82)
    }

    func testTheLineHasNoHoles() {
        let points = (0..<40).map { point(CGFloat($0) * 7.3, 60 + 40 * CGFloat(sin(Double($0)))) }
        let rects = PixelTrace.line(points)
        XCTAssertEqual(rects.count, Int(points.last!.x / 2) + 1)
        for (left, right) in zip(rects, rects.dropFirst()) {
            XCTAssertEqual(left.maxX, right.minX)
            XCTAssertTrue(left.minY < right.maxY && right.minY < left.maxY, "\(left) and \(right) do not touch")
        }
    }

    func testEveryCellSitsOnTheGrid() {
        for rect in PixelTrace.line([point(3.7, 9.1), point(41.2, 30.4)]) {
            for value in [rect.minX, rect.minY, rect.maxX, rect.maxY] {
                XCTAssertEqual(value.truncatingRemainder(dividingBy: 2), 0)
            }
        }
    }

    func testTheAreaStopsAtTheBaseline() {
        let points = [point(0, 20), point(30, 50)]
        let area = PixelTrace.area(points, to: 90)
        XCTAssertTrue(area.allSatisfy { $0.maxY == 90 })
        XCTAssertTrue(zip(PixelTrace.line(points), area).allSatisfy { $0.maxY == $1.minY })
    }

    func testDashesAndEdgeCases() {
        XCTAssertTrue(PixelTrace.line([]).isEmpty)
        XCTAssertEqual(PixelTrace.line([point(4, 4)]).count, 1)
        XCTAssertEqual(PixelTrace.line([point(4, 4), point(4, 20)]), [CGRect(x: 4, y: 4, width: 2, height: 18)])
        XCTAssertEqual(PixelTrace.line([point(0, 0), point(15, 0)], dash: .init(on: 2, off: 2)).map(\.minX), [0, 2, 8, 10])
    }
}
