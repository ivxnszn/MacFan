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
    private var preferencesLoop: ObservationLoop?

    init(model: AppModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        super.init()
        preferencesLoop = ObservationLoop { [weak self] in
            // Read before the window exists, or the loop would never watch them.
            let style = settings.style
            _ = settings.language
            self?.window?.title = LocalizedCopy.text("MacFan Settings")
            self?.window?.wear(style)
        }
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 640),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.titlebarAppearsTransparent = true
            window.delegate = self
            window.center()
            self.window = window
        }
        window?.title = LocalizedCopy.text("MacFan Settings")
        window?.wear(settings.style)
        if !isContentAttached {
            window?.contentView = NSHostingView(rootView: SettingsView().macFanEnvironment(model: model, settings: settings))
            isContentAttached = true
        }
        model.refreshTrail()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// A closed window must not keep redrawing on every reading.
    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        isContentAttached = false
    }
}

extension NSWindow {
    /// The frame of a window belongs to the style too. Without a mood, its
    /// colours stay calm.
    func wear(_ style: AppStyle, _ mood: PixelMood? = nil) {
        let theme = mood.map { PixelTheme(style: style, mood: $0) } ?? .window(style)
        appearance = NSAppearance(named: style.isLight ? .aqua : .darkAqua)
        backgroundColor = NSColor(style == .pocket ? PixelTheme.window(.pocket).ground : theme.ground)
    }
}

enum SettingsOpener {
    static func show() {
        NotificationCenter.default.post(name: .macFanShowSettings, object: nil)
    }
}
