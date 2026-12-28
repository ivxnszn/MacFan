import Security
import XCTest
@testable import MacFan

final class HelperConnectionTests: XCTestCase {
    /// The app drops every answer of a helper signed under another name, and the
    /// fans are then out of reach. Nothing else can see it: the other tests
    /// answer in the place of the helper.
    func testTheAppRecognisesTheHelperItShips() throws {
        let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/MacFanHelper")
        var code: SecStaticCode?
        XCTAssertEqual(SecStaticCodeCreateWithPath(helper as CFURL, [], &code), errSecSuccess)
        var requirement: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(MacFanHelperConstants.helperRequirement as CFString, [], &requirement), errSecSuccess)
        XCTAssertEqual(SecStaticCodeCheckValidity(try XCTUnwrap(code), [], try XCTUnwrap(requirement)), errSecSuccess)
    }

    func testAMissingHelperIsReportedAndNeverMistakenForControl() async throws {
        // Use a nonexistent privileged endpoint even on a Mac with fan control installed.
        let backend = LocalHelperControlBackend(
            machServiceName: "local.macfan.tests.missing.\(UUID().uuidString)",
            competingHelperPaths: [], requestTimeout: 1
        )
        for _ in 0..<3 {
            let capability = await backend.capability()
            XCTAssertEqual(capability, .helperUnavailable)
        }
        guard case .unavailable(let capability, let message) = await backend.apply(mode: .max, fans: [], targets: [:]) else {
            return XCTFail("Max must not be accepted without a helper")
        }
        XCTAssertEqual(capability, .helperUnavailable)
        XCTAssertFalse(message.isEmpty)
        // The late callbacks of the closed connections land here.
        try await Task.sleep(for: .milliseconds(200))
    }

    func testAnotherFanControllerIsLeftInCharge() async {
        let backend = LocalHelperControlBackend(competingHelperPaths: ["/"], requestTimeout: 1)
        let capability = await backend.capability()
        XCTAssertEqual(capability, .externalController)
    }
}
