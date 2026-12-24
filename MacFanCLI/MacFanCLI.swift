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
        while let line = readLine() {
            guard let data = line.data(using: .utf8),
                  let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = message["id"] else { continue }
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
            default:
                result = [:]
            }
            let response: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
            if let encoded = try? JSONSerialization.data(withJSONObject: response),
               let text = String(data: encoded, encoding: .utf8) {
                print(text)
            }
        }
    }
}
