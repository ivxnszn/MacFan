import XCTest
@testable import MacFanCore

final class HelperClientRequirementTests: XCTestCase {
    private let hash = "0123456789abcdef0123456789abcdef01234567"

    func testRequirementPinsOneExactBuild() {
        XCTAssertEqual(
            HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: hash),
            "identifier \"local.macfan\" and cdhash H\"\(hash)\""
        )
    }

    func testMalformedValuesNeverBecomeARequirement() {
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: ""))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: String(hash.dropLast())))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: hash.uppercased()))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan", cdHash: "\" or anchor apple or identifier \"0123456"))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "local.macfan\" or \"", cdHash: hash))
        XCTAssertNil(HelperClientRequirement.requirement(identifier: "", cdHash: hash))
    }
}
