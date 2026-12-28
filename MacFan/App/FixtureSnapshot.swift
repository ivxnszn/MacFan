import AppKit

/// Lets a review photograph a screen without recording the display. The app
/// draws its own window into a file, then quits. It exists only in the isolated
/// process of `MACFAN_UI_TEST_MODE`.
///
/// - `MACFAN_UI_TEST_SNAPSHOT`: where the PNG goes.
/// - `MACFAN_UI_TEST_SIZE`: the size of the window, for example `1180x2400`.
/// - `MACFAN_UI_TEST_PAGE`: the page of the dashboard to open.
/// - `MACFAN_UI_TEST_WAIT`: seconds before the picture, 1.6 by default.
@MainActor
enum FixtureSnapshot {
    private static let environment = ProcessInfo.processInfo.environment

    static var page: DashboardTab? {
        guard UITestScenario.isActive else { return nil }
        return environment["MACFAN_UI_TEST_PAGE"].flatMap(DashboardTab.init)
    }

    static func takeIfAsked() {
        guard UITestScenario.isActive, let path = environment["MACFAN_UI_TEST_SNAPSHOT"] else { return }
        let wait = environment["MACFAN_UI_TEST_WAIT"].flatMap(Double.init) ?? 1.6
        Task { @MainActor in
            guard var window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) else { exit(1) }
            if let size, let content = window.contentView {
                // A window with a title never grows past the screen. One
                // without can hold the whole page.
                let sheet = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
                sheet.isReleasedWhenClosed = false
                // One point of it stays on the screen, in the corner, so whoever uses
                // the Mac meanwhile does not point at the picture.
                if let screen = NSScreen.main?.frame { sheet.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 1, y: screen.minY + 1)) }
                sheet.appearance = window.appearance
                // The pointer of whoever is using this Mac must not choose a moment.
                sheet.ignoresMouseEvents = true
                window.contentView = nil
                sheet.contentView = content
                sheet.orderFrontRegardless()
                window = sheet
            }
            try? await Task.sleep(for: .seconds(wait))
            write(window, to: path)
            exit(0)
        }
    }

    private static var size: NSSize? {
        let parts = (environment["MACFAN_UI_TEST_SIZE"] ?? "").split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : nil
    }

    private static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: picture)
        try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
