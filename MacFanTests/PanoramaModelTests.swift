import XCTest
@testable import MacFan

@MainActor
final class PanoramaModelTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func trail(isLive: Bool = true) -> PanoramaTrail {
        PanoramaTrail(start: start, end: start.addingTimeInterval(600), celsius: [50, 60, 90, nil, nil, nil, 70, 65, 62, 61], fans: [], isLive: isLive)
    }

    func testThePointerIsForgottenAndAClickIsKept() {
        let panorama = PanoramaModel(), trail = trail()
        panorama.hover(2, in: trail)
        XCTAssertEqual(panorama.cursor?.celsius, 90)
        panorama.hover(nil, in: trail)
        XCTAssertNil(panorama.cursor)
        panorama.pin(2, in: trail)
        panorama.hover(7, in: trail)
        XCTAssertEqual(panorama.cursor?.celsius, 90, "a kept moment ignores the pointer")
        panorama.pin(7, in: trail)
        XCTAssertFalse(panorama.isPinned)
        panorama.release()
        XCTAssertNil(panorama.cursor)
    }

    /// The last column is the live reading. It needs no cursor.
    func testNowIsNotAPastMoment() {
        let panorama = PanoramaModel()
        panorama.hover(9, in: trail())
        XCTAssertNil(panorama.cursor)
        panorama.hover(9, in: trail(isLive: false))
        XCTAssertEqual(panorama.cursor?.celsius, 61)
    }

    func testAnOpenedDayStartsAtItsPeakAndEscapeClosesOneLayerAtATime() {
        let router = DashboardRouter()
        router.selectedTab = .history
        router.panorama.open(start, trail: trail(isLive: false))
        XCTAssertEqual(router.panorama.cursor?.celsius, 90)
        router.isPaletteOpen = true
        router.goBack()
        XCTAssertFalse(router.isPaletteOpen)
        XCTAssertNotNil(router.panorama.cursor)
        router.goBack()
        XCTAssertNil(router.panorama.day, "the day and its moment close together, as the button does")
        XCTAssertNil(router.panorama.cursor)
        XCTAssertEqual(router.selectedTab, .history)
        router.goBack()
        XCTAssertEqual(router.selectedTab, .now)
    }

    func testAChosenThresholdKeepsTheNearestCooling() {
        let policy = SmartBoostPolicy.nearest(to: 88)
        XCTAssertEqual(policy.triggerCelsius, 88)
        XCTAssertEqual(policy.cooldownHold, SmartBoostPolicy.quiet.cooldownHold)
        XCTAssertEqual(SmartBoostPolicy.nearest(to: 80), .comfort)
    }

    func testTheArrowsLeaveNowWithoutTheMouse() {
        let panorama = PanoramaModel(), trail = trail()
        panorama.step(-1, in: trail)
        XCTAssertEqual(panorama.cursor?.celsius, 62, "the column before now")
        XCTAssertTrue(panorama.isPinned)
        panorama.step(1, in: trail)
        XCTAssertNil(panorama.cursor, "and back to now")
    }

    func testAPastDayStaysInHistory() {
        let router = DashboardRouter()
        router.selectedTab = .history
        router.panorama.open(start, trail: trail(isLive: false))
        router.selectedTab = .now
        XCTAssertNil(router.panorama.day, "its peak would pass for the temperature of now")
        XCTAssertNil(router.panorama.cursor)
    }

    /// On thirty days the last column holds two hours, and now.
    func testARecentEventCanBeKept() {
        let panorama = PanoramaModel(), trail = trail()
        panorama.pin(start.addingTimeInterval(590), celsius: 93, in: trail)
        XCTAssertEqual(panorama.cursor?.celsius, 93)
        XCTAssertTrue(panorama.isPinned)
        let asked = panorama.asked
        panorama.pin(start.addingTimeInterval(590), celsius: 93, in: trail)
        XCTAssertGreaterThan(panorama.asked, asked, "the same moment asks again who was heating")
    }
}
