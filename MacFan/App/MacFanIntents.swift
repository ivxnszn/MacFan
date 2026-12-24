import AppIntents
import Foundation

struct ThermalStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Mac thermal status"
    static var description = IntentDescription("Reads the local MacFan thermal status. This never changes fan control.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let report = MacFanStatusStore.load()
        let cpu = report?.cpuCelsius.map { String(format: "%.0f°C", $0) } ?? "unavailable"
        let summary = report?.throttleSummary ?? "MacFan is not publishing a status yet."
        return .result(value: "CPU \(cpu). \(summary)")
    }
}

struct CoolBurstIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Cool Burst"
    static var description = IntentDescription("Asks the running MacFan app to start a 10-minute Cool Burst. Fan control still requires the verified helper.")

    func perform() async throws -> some IntentResult {
        CoolBurstRequest.request()
        NotificationCenter.default.post(name: .macFanCoolBurstRequested, object: nil)
        DistributedNotificationCenter.default().post(name: .macFanCoolBurstRequested, object: nil)
        return .result()
    }
}

struct MacFanShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ThermalStatusIntent(), phrases: ["Mac thermal status in \(.applicationName)"], shortTitle: "Thermal status", systemImageName: "thermometer.medium")
        AppShortcut(intent: CoolBurstIntent(), phrases: ["Cool Burst in \(.applicationName)"], shortTitle: "Cool Burst", systemImageName: "fanblades")
    }
}

extension Notification.Name {
    static let macFanCoolBurstRequested = Notification.Name("local.macfan.coolBurstRequested")
    static let macFanSalamanderNoticed = Notification.Name("local.macfan.salamanderNoticed")
}
