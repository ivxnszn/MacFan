import AppIntents
import Foundation

struct ThermalStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Mac thermal status"
    static let description = IntentDescription("Reads the local MacFan thermal status. This never changes fan control.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let report = MacFanStatusStore.loadFresh() else {
            return .result(value: LocalizedCopy.text("MacFan is not running, so there is no current reading."))
        }
        let cpu = report.cpuCelsius.map { TemperatureUnit.current.degreesWithUnit($0) } ?? LocalizedCopy.text("unavailable")
        let summary = CoderDiagnostics.throttleSummary(slowedSeconds: report.throttledSecondsLast24h)
        return .result(value: LocalizedCopy.format("CPU %@. %@", cpu, summary))
    }
}

struct CoolBurstIntent: AppIntent {
    static let title: LocalizedStringResource = "Cool for 10 minutes"
    static let description = IntentDescription("Asks the running MacFan app to run the fans at full speed for 10 minutes. Fan control still requires the verified helper.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MacFanIntentBridge.requestCoolBurst()
        }
        return .result()
    }
}

/// Cool Burst from Shortcuts stays inside the MacFan process. A preference or
/// a distributed notification is not treated as authorization.
@MainActor
enum MacFanIntentBridge {
    static weak var model: AppModel?
    private static var pendingCoolBurst = false

    static func attach(_ model: AppModel) {
        self.model = model
        consumePending()
    }

    static func requestCoolBurst() {
        pendingCoolBurst = true
        consumePending()
    }

    static func consumePending() {
        guard pendingCoolBurst, let model, model.pendingMode == nil else { return }
        pendingCoolBurst = false
        model.startCoolBurst()
    }
}

struct MacFanShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ThermalStatusIntent(), phrases: ["Mac thermal status in \(.applicationName)"], shortTitle: "Thermal status", systemImageName: "thermometer.medium")
        AppShortcut(intent: CoolBurstIntent(), phrases: ["Cool my Mac with \(.applicationName)", "Cool Burst in \(.applicationName)"], shortTitle: "Cool for 10 min", systemImageName: "fanblades")
    }
}

extension Notification.Name {
    static let macFanSalamanderNoticed = Notification.Name("local.macfan.salamanderNoticed")
}
