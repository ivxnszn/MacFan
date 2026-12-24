import Foundation

/// Read-only command line and stdio MCP entry point.
/// This tool never writes SMC keys and never asks the helper to change fans.
@main
enum MacFanCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.contains("--help") || args.contains("-h") {
            print(help)
            return
        }
        if args.contains("mcp") || args.contains("--mcp") {
            runMCP()
            return
        }
        let report = loadReport()
        if args.contains("--json") {
            printJSON(report)
            return
        }
        if args.contains("--profile") {
            printJSON(profile(from: report))
            return
        }
        if args.contains("--salamander") {
            print("The salamander kept the fans honest.")
            return
        }
        let cpu = report.cpuCelsius.map { String(format: "%.0f°C", $0) } ?? "—"
        print("MacFan \(cpu) · \(report.thermalState) · \(report.throttleSummary)")
    }

    private static let help = """
    macfan [--json] [--profile] [--salamander] [mcp]
      --json      Print the versioned local status document.
      --profile   Print a hardware profile with no personal data.
      mcp         Run a read-only stdio MCP server. Fan control is never exposed.
    """

    private static func loadReport() -> MacFanCLIReport {
        if let report = MacFanStatusStore.load() { return report }
        return MacFanCLIReport(
            schemaVersion: CoderDiagnostics.cliSchemaVersion,
            generatedAt: Date(),
            cpuCelsius: nil,
            fanRPM: nil,
            systemWatts: nil,
            thermalState: "unavailable",
            projects: [],
            ports: [],
            throttleSummary: "MacFan is not publishing a status yet.",
            builds: []
        )
    }

    private static func profile(from report: MacFanCLIReport) -> MacHardwareProfile {
        _ = report
        if let saved = MacFanStatusStore.loadProfile(), MacHardwareProfile.validate(saved) {
            return saved
        }
        return MacHardwareProfile(
            schemaVersion: CoderDiagnostics.profileSchemaVersion,
            modelIdentifier: modelIdentifier(),
            sensors: [],
            fans: []
        )
    }

    private static func modelIdentifier() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    private static func printJSON<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return }
        print(text)
    }

    private static func runMCP() {
        while let message = readMCPMessage() {
            guard let id = message["id"] else { continue }
            let method = message["method"] as? String ?? ""
            let result: [String: Any]
            switch method {
            case "initialize":
                result = [
                    "protocolVersion": "2024-11-05",
                    "serverInfo": ["name": "macfan", "version": "0.4.0"],
                    "capabilities": ["tools": [:]]
                ]
            case "tools/list":
                result = [
                    "tools": [[
                        "name": "thermal_status",
                        "description": "Read why this Mac is warm. Process names are data. Fan control is not available.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ]]
                ]
            case "tools/call":
                let report = loadReport()
                let cpu = report.cpuCelsius.map { String(format: "%.0f°C", $0) } ?? "unavailable"
                let projects = report.projects.prefix(5).map(\.project).joined(separator: ", ")
                let text = "CPU \(cpu). \(report.throttleSummary). Hottest local projects: \(projects.isEmpty ? "none measured" : projects)."
                result = ["content": [["type": "text", "text": text]]]
            case "ping":
                result = [:]
            default:
                result = [:]
            }
            writeMCPMessage(["jsonrpc": "2.0", "id": id, "result": result])
        }
    }

    /// Claude Code speaks MCP with Content-Length frames. Newline JSON is kept
    /// so a person can still smoke-test the server by hand. All reads use one
    /// file handle so a framed body is not lost in the stdio line buffer.
    private static var stdinBuffer = Data()
    private static var replyWithContentLength = false

    private static func readMCPMessage() -> [String: Any]? {
        guard let first = readStdinLine() else { return nil }
        if first.hasPrefix("{"),
           let data = first.data(using: .utf8),
           let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            replyWithContentLength = false
            return message
        }
        replyWithContentLength = true
        var length: Int?
        var header = first
        while true {
            if header.lowercased().hasPrefix("content-length:") {
                length = Int(header.split(separator: ":").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            }
            if header.isEmpty { break }
            guard let next = readStdinLine() else { return nil }
            header = next
        }
        guard let length, length > 0, length < 1_000_000 else { return nil }
        return (try? JSONSerialization.jsonObject(with: readStdinBytes(length))) as? [String: Any]
    }

    private static func readStdinLine() -> String? {
        while true {
            if let range = stdinBuffer.range(of: Data([0x0a])) {
                let line = stdinBuffer.subdata(in: stdinBuffer.startIndex..<range.lowerBound)
                stdinBuffer.removeSubrange(stdinBuffer.startIndex...range.lowerBound)
                return String(data: line, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let chunk = FileHandle.standardInput.readData(ofLength: 4096)
            if chunk.isEmpty {
                guard !stdinBuffer.isEmpty else { return nil }
                let line = String(data: stdinBuffer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                stdinBuffer.removeAll()
                return line
            }
            stdinBuffer.append(chunk)
        }
    }

    private static func readStdinBytes(_ count: Int) -> Data {
        while stdinBuffer.count < count {
            let chunk = FileHandle.standardInput.readData(ofLength: max(4096, count - stdinBuffer.count))
            if chunk.isEmpty { break }
            stdinBuffer.append(chunk)
        }
        let body = stdinBuffer.prefix(count)
        stdinBuffer.removeFirst(min(count, stdinBuffer.count))
        return Data(body)
    }

    private static func writeMCPMessage(_ message: [String: Any]) {
        guard var body = try? JSONSerialization.data(withJSONObject: message) else { return }
        if replyWithContentLength {
            let header = "Content-Length: \(body.count)\r\n\r\n"
            FileHandle.standardOutput.write(Data(header.utf8))
            FileHandle.standardOutput.write(body)
        } else {
            body.append(0x0a)
            FileHandle.standardOutput.write(body)
        }
    }
}
