import XCTest
@testable import MacFanCore

final class HelperClientRequirementTests: XCTestCase {
    private let sampleCDHash = "0123456789abcdef0123456789abcdef01234567"

    func testRequirementPinsOneExactBuild() {
        XCTAssertEqual(
            HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: sampleCDHash),
            "identifier \"local.macfan\" and cdhash H\"\(sampleCDHash)\""
        )
    }

    func testMalformedValuesNeverBecomeARequirement() {
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: ""))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: String(sampleCDHash.dropLast())))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: sampleCDHash.uppercased()))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: "\" or anchor apple or identifier \"0123456"))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan\" or \"", cdHash: sampleCDHash))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "", cdHash: sampleCDHash))
    }
}
