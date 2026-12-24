import XCTest
@testable import MacFanCore

final class DomainSmokeTests: XCTestCase {
    func testSmartBoostAndSafetyCompileOnLinux() {
        var engine = SmartBoostEngine(policy: SmartBoostPolicy(triggerCelsius: 85, cooldownDelta: 10, cooldownHold: 60))
        XCTAssertTrue(engine.update(temperature: 90, at: Date(timeIntervalSince1970: 0)))
        let limit = HelperFanLimit(id: 0, minimumRPM: 2_000, maximumRPM: 6_800)
        XCTAssertTrue(limit.isValid)
        XCTAssertTrue(
            PreflightResponseVerifier.confirmed(
                before: 2_400,
                after: 4_000,
                target: 6_800,
                targetReadback: 6_790,
                limit: limit
            )
        )
    }
}
