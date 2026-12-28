import Foundation

enum MacFanHelperConstants {
    static let machServiceName = "local.macfan.helper"
    /// What the app asks of the process that answers under that name.
    static let helperRequirement = "identifier \"local.macfan.helper\""
    static let configurationPath = "/Library/Application Support/MacFan/helper-config.plist"
    static let appBundleIdentifier = "local.macfan"
    static let protocolVersion = 1

    static let competingControllerPaths = [
        "/Library/PrivilegedHelperTools/com.crystalidea.macsfancontrol.smcwrite",
        "/Library/LaunchDaemons/com.crystalidea.macsfancontrol.smcwrite.plist"
    ]
}

/// Deliberately narrow root-helper surface. It exposes no SMC key, byte,
/// filesystem, process, or shell-command primitive.
@objc protocol MacFanControlXPC {
    func capabilities(
        with reply: @escaping @Sendable (
            Bool, Bool, [NSNumber], [NSNumber], [NSNumber], [NSNumber], String
        ) -> Void
    )

    func preflight(with reply: @escaping @Sendable (Bool, String) -> Void)

    /// Supported modes are `max` and `manual`. Manual requests must contain
    /// exactly one entry for every helper-discovered fan. Max accepts no
    /// client targets and uses helper-discovered maxima.
    func setMode(
        _ mode: String,
        fanIDs: [NSNumber],
        rpms: [NSNumber],
        reply: @escaping @Sendable (Bool, [NSNumber], [NSNumber], String) -> Void
    )

    func restoreSystem(with reply: @escaping @Sendable (Bool, String) -> Void)
    func heartbeat(with reply: @escaping @Sendable (Bool) -> Void)
}
