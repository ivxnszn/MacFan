import AppKit
import CoreText
import SwiftUI

/// One place for arrival haptics, so each change is felt once no matter which
/// surfaces are open. Buttons tick on press; this one thunks when the hardware
/// confirms.
@MainActor
final class FeedbackCoordinator {
    private let model: AppModel
    private var loop: ObservationLoop?
    private var lastMode: FanMode
    private var couldControl: Bool

    init(model: AppModel) {
        self.model = model
        lastMode = model.activeMode
        couldControl = model.capability.canControl
        loop = ObservationLoop { [weak self] in self?.update() }
    }

    private func update() {
        let mode = model.activeMode, canControl = model.capability.canControl
        if mode != lastMode || (canControl && !couldControl) { MacFanHaptics.success() }
        lastMode = mode
        couldControl = canControl
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    let settings = AppSettings()
    private var statusController: StatusItemController?
    private var dashboardController: DashboardWindowController?
    private var settingsController: SettingsWindowController?
    private var fixturePopoverWindow: NSWindow?
    private var alertCoordinator: AlertCoordinator?
    private var feedbackCoordinator: FeedbackCoordinator?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var windowObservers: [NSObjectProtocol] = []
    private var isCoordinatingTermination = false
    private var secretKeyMonitor: Any?
    private var secretTyped = ""
    private var hasRepliedToTermination = false
    private var terminationRestoreTask: Task<Void, Never>?
    private var terminationDeadlineTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        registerPixelFonts()
        dashboardController = DashboardWindowController(model: model, settings: settings)
        settingsController = SettingsWindowController(model: model, settings: settings)
        statusController = StatusItemController(model: model, settings: settings) { [weak self] tab in
            self?.dashboardController?.show(tab: tab)
        }
        windowObservers.append(
            NotificationCenter.default.addObserver(
                forName: .macFanShowSettings,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.settingsController?.show() }
            }
        )
        observeSleepWake()
        observeDashboardVisibility()
        if !UITestScenario.isActive {
            observeSecretKeyboardCode()
        }
        MacFanIntentBridge.attach(model)
        // UI fixtures must be deterministic even when a developer's normal
        // preferences have the optional popover modules hidden.
        if UITestScenario.isActive {
            settings.showPopoverFanBank = true
        }
        if !UITestScenario.isActive {
            alertCoordinator = AlertCoordinator(model: model, settings: settings)
            feedbackCoordinator = FeedbackCoordinator(model: model)
            // Unit tests run inside the app.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
                statusController?.introduceOnce()
            }
        }
        model.start()
        if UITestScenario.isActive {
            if ProcessInfo.processInfo.environment["MACFAN_UI_TEST_POPOVER"] == "1" {
                showPopoverFixture()
            } else if ProcessInfo.processInfo.environment["MACFAN_UI_TEST_SETTINGS"] == "1" {
                settingsController?.show()
            } else {
                dashboardController?.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !isCoordinatingTermination { model.stop() }
        terminationRestoreTask?.cancel()
        terminationDeadlineTask?.cancel()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(workspaceCenter.removeObserver)
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        workspaceObservers.removeAll()
        windowObservers.removeAll()
        if let secretKeyMonitor {
            NSEvent.removeMonitor(secretKeyMonitor)
            self.secretKeyMonitor = nil
        }
    }

    private func registerPixelFonts() {
        for face in PixelFace.allCases {
            guard let url = Bundle.main.url(forResource: face.rawValue, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// The caption in the sky is a secret, so the code must work without first
    /// focusing the drawing. Letters are observed and never swallowed.
    private func observeSecretKeyboardCode() {
        secretKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let chars = event.charactersIgnoringModifiers else { return event }
            let letters = chars.filter(\.isLetter)
            guard !letters.isEmpty else { return event }
            self.secretTyped.append(contentsOf: letters)
            if self.secretTyped.count > 16 {
                self.secretTyped.removeFirst(self.secretTyped.count - 16)
            }
            if Secrets.consumeKeyboardCode(&self.secretTyped) {
                NotificationCenter.default.post(name: .macFanSalamanderNoticed, object: nil)
            }
            return event
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isCoordinatingTermination else { return .terminateLater }
        isCoordinatingTermination = true
        hasRepliedToTermination = false

        // Ask the helper to restore System before allowing the process to exit.
        // XPC continuations cannot always be cancelled while a firmware
        // preflight is in flight, so keep the app responsive with a firm
        // deadline. If that deadline wins, the helper's independent heartbeat
        // lease still releases every fan when this process disappears.
        terminationRestoreTask = Task { @MainActor [weak self, weak sender] in
            guard let self else {
                sender?.reply(toApplicationShouldTerminate: true)
                return
            }
            await model.stopAndRestore()
            finishTermination(sender)
        }
        terminationDeadlineTask = Task { @MainActor [weak self, weak sender] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.finishTermination(sender)
        }
        return .terminateLater
    }

    private func finishTermination(_ sender: NSApplication?) {
        guard !hasRepliedToTermination else { return }
        hasRepliedToTermination = true
        terminationRestoreTask?.cancel()
        terminationDeadlineTask?.cancel()
        sender?.reply(toApplicationShouldTerminate: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        dashboardController?.show()
        return true
    }

    private func observeSleepWake() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.model.handleSleep()
                }
            }
        )
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.model.handleWake()
                }
            }
        )
    }

    /// `NSWindowDelegate.windowWillClose` is not called when a window is
    /// minimized or fully occluded. Track those transitions without replacing
    /// DashboardWindowController's delegate, so adaptive polling and page-level
    /// samplers can pause while preserving every transient SwiftUI selection.
    private func observeDashboardVisibility() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.didChangeOcclusionStateNotification
        ]
        for name in names {
            windowObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                    let window = notification.object as? NSWindow
                    MainActor.assumeIsolated {
                        guard let self, let window, window.identifier == DashboardWindowController.windowIdentifier else { return }
                        let isActuallyVisible = window.isVisible
                            && !window.isMiniaturized
                            && window.occlusionState.contains(.visible)
                        self.model.setSurface(.dashboard, visible: isActuallyVisible)
                    }
                }
            )
        }
    }

    /// A regular host window for deterministic visual and accessibility QA of
    /// the otherwise transient menu-bar popover. It is reachable only in the
    /// isolated UI-test fixture process; production still uses `NSPopover`.
    private func showPopoverFixture() {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: PopoverView.size(for: settings.style, hasFans: true)),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacFan — Popover Preview"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: PopoverView(actions: PopoverActions(
                showDashboard: { [weak self] tab in
                    self?.fixturePopoverWindow?.orderOut(nil)
                    self?.dashboardController?.show(tab: tab)
                },
                showSettings: { SettingsOpener.show() },
                quit: { NSApp.terminate(nil) }
            ))
            .macFanEnvironment(model: model, settings: settings)
        )
        fixturePopoverWindow = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        model.surfaceDidShow(.popover)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow === fixturePopoverWindow else { return }
        fixturePopoverWindow = nil
        model.surfaceDidHide(.popover)
    }
}

@main
struct MacFanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .macFanEnvironment(model: appDelegate.model, settings: appDelegate.settings)
        }
    }
}
