import XCTest
@testable import MacFanCore

final class MacFanMCPTests: XCTestCase {
    private func ask(_ line: String, report: MacFanCLIReport? = nil) throws -> [String: Any] {
        let reply = try XCTUnwrap(MacFanMCP.respond(to: line, report: { report }))
        XCTAssertFalse(reply.contains("\n"), "stdio messages are one line each")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
    }

    func testInitializeAgreesOnAKnownVersion() throws {
        let known = try ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#)
        XCTAssertEqual((known["result"] as? [String: Any])?["protocolVersion"] as? String, "2024-11-05")
        let unknown = try ask(#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        XCTAssertEqual((unknown["result"] as? [String: Any])?["protocolVersion"] as? String, MacFanMCP.supportedVersions[0])
        XCTAssertEqual(unknown["id"] as? String, "a")
    }

    func testNotificationsGetNoReply() {
        XCTAssertNil(MacFanMCP.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, report: { nil }))
    }

    func testOnlyAReadOnlyToolIsOffered() throws {
        let reply = try ask(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let tools = try XCTUnwrap((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.map { $0["name"] as? String }, ["thermal_status"])
        XCTAssertEqual((tools[0]["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool, true)
    }

    func testClosedAppIsReportedAsClosed() throws {
        let reply = try ask(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"thermal_status"}}"#)
        let content = try XCTUnwrap((reply["result"] as? [String: Any])?["content"] as? [[String: Any]])
        XCTAssertEqual(content.first?["text"] as? String, MacFanStatusText.closed)
    }

    func testUnknownRequestsAreErrors() throws {
        func code(_ line: String) throws -> Int? { (try ask(line)["error"] as? [String: Any])?["code"] as? Int }
        XCTAssertEqual(try code(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"set_fan"}}"#), -32602)
        XCTAssertEqual(try code(#"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#), -32601)
        XCTAssertEqual(try code("not json"), -32700)
        XCTAssertEqual(try code("[]"), -32600)
    }

    func testTheConnectionCommandSurvivesAnyFolderName() {
        XCTAssertEqual(
            AgentConnection.claudeCodeCommand(tool: "/Applications/MacFan.app/Contents/Helpers/macfan"),
            "claude mcp add --scope user macfan -- '/Applications/MacFan.app/Contents/Helpers/macfan' mcp"
        )
        XCTAssertEqual(
            AgentConnection.claudeCodeCommand(tool: "/Users/me/It's mine/macfan"),
            "claude mcp add --scope user macfan -- '/Users/me/It'\\''s mine/macfan' mcp"
        )
    }
}
