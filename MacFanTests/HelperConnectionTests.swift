import XCTest
@testable import MacFan

/// The one part of the helper client that a Mac without the helper can prove:
/// a failed connection is reported, promptly and as often as it is asked for.
/// The callbacks arrive on a queue that belongs to XPC.
final class HelperConnectionTests: XCTestCase {
    func testAMissingHelperIsReportedAndNeverMistakenForControl() async throws {
        try XCTSkipIf(
            FileManager.default.fileExists(atPath: "/Library/PrivilegedHelperTools/local.macfan.helper"),
            "This Mac has the helper, and a test must not reach the fans."
        )
        let backend = LocalHelperControlBackend(competingHelperPaths: [], requestTimeout: 1)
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
