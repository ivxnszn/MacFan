import AppKit
import SwiftUI

@MainActor
final class DashboardWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let model: AppModel
    private let settings: AppSettings
    // NSWindow always vends a default contentView, so nil-checking it cannot
    // tell us whether the SwiftUI hierarchy is attached.
    private var isContentAttached = false
    private let router = DashboardRouter()
    private var styleLoop: ObservationLoop?
    /// Below this the two columns of a page no longer stand side by side.
    private static let smallestSize = NSSize(width: 900, height: 560)
    nonisolated static let windowIdentifier = NSUserInterfaceItemIdentifier("macfan.dashboard")

    init(model: AppModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.identifier = Self.windowIdentifier
        window.title = "MacFan"
        window.minSize = Self.smallestSize
        window.titlebarAppearsTransparent = true
        // The picture runs to the top edge, with the tabs on it.
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.center()
        super.init()
        window.delegate = self
        styleLoop = ObservationLoop { [weak self] in self?.window.wear(settings.style, model.thermal.mood) }
    }

    /// As large as is useful, and never wider or taller than the screen.
    private static var initialSize: NSSize {
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1_440, height: 900)
        return NSSize(width: min(1_360, screen.width - 24), height: min(900, screen.height - 40))
    }

    private func attachContent() {
        window.title = "MacFan"
        let content = NSHostingView(
            rootView: DashboardView(router: router)
                .macFanEnvironment(model: model, settings: settings)
        )
        // The window sets its own smallest size. By default the whole page is
        // measured again after every reading to work one out.
        content.sizingOptions = []
        window.contentView = content
        isContentAttached = true
    }

    func show(tab: DashboardTab? = nil) {
        if let tab { router.selectedTab = tab }
        if !isContentAttached {
            attachContent()
        }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        model.surfaceDidShow(.dashboard)
    }

    /// The hosting view clears the smallest size of the window it fills, so the
    /// limit is held here.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: max(frameSize.width, Self.smallestSize.width), height: max(frameSize.height, Self.smallestSize.height))
    }

    func windowWillClose(_ notification: Notification) {
        window.contentView = nil
        isContentAttached = false
        // The window opens again on now, never on a moment kept last week.
        router.panorama.closeDay()
        model.surfaceDidHide(.dashboard)
    }
}
