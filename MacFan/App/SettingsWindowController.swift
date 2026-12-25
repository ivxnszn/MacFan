import AppKit
import Combine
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
    private var languageObservers = Set<AnyCancellable>()

    init(model: AppModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        super.init()
        settings.$language
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.attachContent() }
            .store(in: &languageObservers)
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
        attachContent()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func attachContent() {
        guard let window else { return }
        window.title = LocalizedCopy.text("MacFan Settings")
        window.contentView = NSHostingView(
            rootView: SettingsView()
                .environmentObject(AppSession(model: model))
                .environmentObject(model.thermal)
                .environmentObject(model.control)
                .environmentObject(model.coder)
                .environmentObject(settings)
                .environment(\.locale, settings.locale)
        )
    }
}

enum SettingsOpener {
    static func show() {
        NotificationCenter.default.post(name: .macFanShowSettings, object: nil)
    }
}
