import AppKit
import SwiftUI

extension Notification.Name {
    static let macFanShowSettings = Notification.Name("local.macfan.showSettings")
}

/// Owns a real Settings window. `showSettingsWindow:` is not a reliable
/// AppKit action for a menu-bar app on current macOS.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let settings: AppSettings
    private var window: NSWindow?

    init(model: AppModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        super.init()
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "MacFan Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(
                rootView: SettingsView()
                    .environmentObject(model)
                    .environmentObject(settings)
                    .environment(\.locale, settings.locale)
            )
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

enum SettingsOpener {
    static func show() {
        NotificationCenter.default.post(name: .macFanShowSettings, object: nil)
    }
}
