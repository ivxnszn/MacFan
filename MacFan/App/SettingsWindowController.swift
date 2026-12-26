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
    // NSWindow always vends a default contentView, so its absence says nothing.
    private var isContentAttached = false
    private var titleLoop: ObservationLoop?

    init(model: AppModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        super.init()
        titleLoop = ObservationLoop { [weak self] in
            _ = settings.language
            self?.updateTitle()
        }
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        updateTitle()
        if !isContentAttached {
            window?.contentView = NSHostingView(rootView: SettingsView().macFanEnvironment(model: model, settings: settings))
            isContentAttached = true
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// A closed window must not keep redrawing on every reading.
    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        isContentAttached = false
    }

    private func updateTitle() {
        window?.title = LocalizedCopy.text("MacFan Settings")
    }
}

enum SettingsOpener {
    static func show() {
        NotificationCenter.default.post(name: .macFanShowSettings, object: nil)
    }
}
