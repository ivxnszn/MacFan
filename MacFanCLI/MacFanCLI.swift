import Foundation

/// Read-only command line and stdio MCP entry point.
/// This tool never writes SMC keys and never asks the helper to change fans.
@main
enum MacFanCLI {
    private static let help = """
    macfan               One-line status, for a shell prompt or a status line.
    macfan --json        The versioned local status document.
    macfan --profile     A hardware profile with no personal data.
    macfan mcp           A read-only stdio MCP server. It cannot control fans.
    macfan --version

    Exit status 1 means MacFan is not running, so there is no current reading.
    """

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments.first {
        case nil:
            guard let report = MacFanStatusStore.loadFresh() else { return quitWithoutReading() }
            print(MacFanStatusText.short(report))
        case "--json":
            guard let report = MacFanStatusStore.loadFresh() else { return quitWithoutReading() }
            printJSON(report)
        case "--profile":
            printJSON(MacFanStatusStore.loadProfile().flatMap { MacHardwareProfile.validate($0) ? $0 : nil } ?? emptyProfile())
        case "mcp", "--mcp":
            while let line = readLine() {
                guard !line.isEmpty,
                      let reply = MacFanMCP.respond(to: line, report: { MacFanStatusStore.loadFresh() }) else { continue }
                print(reply)
                fflush(stdout)
            }
        case "--salamander":
            print(salamander)
        case "--version":
            print("macfan \(MacFanVersion.current)")
        case "--help", "-h":
            print(help)
        default:
            FileHandle.standardError.write(Data("macfan: unknown option \(arguments[0])\n\n\(help)\n".utf8))
            exit(2)
        }
    }

    private static func quitWithoutReading() {
        FileHandle.standardError.write(Data("\(MacFanStatusText.closed)\n".utf8))
        exit(1)
    }

    private static func emptyProfile() -> MacHardwareProfile {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return MacHardwareProfile(
            schemaVersion: CoderDiagnostics.profileSchemaVersion,
            modelIdentifier: String(cString: buffer),
            sensors: [],
            fans: []
        )
    }

    private static func printJSON<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return }
        print(text)
    }

    /// The island's resident, for anyone who looks for it.
    private static var salamander: String {
        IslandSprites.salamander
            .map { $0.map { $0 == "." ? "  " : $0 == "#" ? "▓▓" : $0 == "*" ? "██" : "▒▒" }.joined() }
            .joined(separator: "\n") + "\n\nThe salamander kept the fans honest."
    }
}
