import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let model: AppModel
    private let settings: AppSettings
    private let onShowDashboard: (DashboardTab?) -> Void
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var subscriptions = Set<AnyCancellable>()
    private var lastStatusTitle = ""
    private var lastCapability: ControlCapability?

    init(model: AppModel, settings: AppSettings, onShowDashboard: @escaping (DashboardTab?) -> Void) {
        self.model = model
        self.settings = settings
        self.onShowDashboard = onShowDashboard
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configureStatusItem()
        configurePopover()
        observeModel()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if NSEvent.modifierFlags.contains(.option) {
            model.startCoolBurst()
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = Self.menuBarImage(snapshot: .unavailable, listeningPortCount: 0)
        button.imagePosition = .imageLeft
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.toolTip = LocalizedCopy.text("MacFan — Option-click for a 10-minute Cool Burst after verified experimental control is enabled")
        button.setAccessibilityLabel(LocalizedCopy.text("MacFan thermal status"))
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        // Sized for glanceability while keeping the primary actions above the fold.
        popover.contentSize = NSSize(width: 388, height: 560)
        popover.delegate = self
    }

    private func makePopoverContent() -> NSViewController {
        NSHostingController(
            rootView: PopoverView(onShowDashboard: { [weak self] tab in
                self?.popover.performClose(nil)
                self?.onShowDashboard(tab)
            }, onShowSettings: { [weak self] in
                self?.popover.performClose(nil)
                SettingsOpener.show()
            }, onQuit: { [weak self] in
                self?.popover.performClose(nil)
                NSApp.terminate(nil)
            }).environmentObject(AppSession(model: model))
            .environmentObject(model.thermal)
            .environmentObject(model.control)
            .environmentObject(model.coder)
            .environmentObject(settings)
            .environment(\.locale, settings.locale)
        )
    }

    private func observeModel() {
        Publishers.CombineLatest3(model.thermal.$snapshot, model.control.$capability, model.control.$activeMode)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in self?.renderStatusItem() }
            .store(in: &subscriptions)
        // Unit/format preference changes re-render with the current telemetry.
        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.renderStatusItem()
                self?.refreshPopoverLocaleIfShown()
            }
            .store(in: &subscriptions)
        model.coder.$listeningPorts
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.renderStatusItem() }
            .store(in: &subscriptions)
    }

    private func renderStatusItem() {
        guard let button = statusItem.button else { return }
        let snapshot = model.snapshot
        let mode = model.activeMode
        let capability = model.capability
        let temperature = snapshot.displayTemperature.map { settings.temperatureUnit.degrees($0.celsius) } ?? "—"
        let title: String
        switch settings.menuBarFormat {
        case .iconOnly:
            title = ""
        case .temperature:
            title = " \(temperature)"
        case .temperatureAndMode:
            title = mode == .system ? " \(temperature)" : " \(temperature) · \(mode.uiTitle.uppercased())"
        case .temperatureAndRPM:
            let fans = snapshot.fans
            let rpm = fans.isEmpty ? "—" : "\(Int((fans.map(\.actualRPM).reduce(0, +) / Double(fans.count)).rounded()))"
            title = " \(temperature) · \(rpm)"
        }
        let tooltip = LocalizedCopy.format(
            "MacFan · %@ · %@ · %@ (%@) · Option-click for Cool Burst (needs control)",
            temperature, mode.uiTitle, capability.title, capability.shortReason
        )
        let accessibility = LocalizedCopy.format("%@, %@ mode, %@", temperature, mode.uiTitle, capability.title)
        // Icon-only mode still has to refresh the tooltip and VoiceOver value
        // when the temperature or capability changes.
        if title != lastStatusTitle || capability != lastCapability {
            lastStatusTitle = title
            lastCapability = capability
            button.title = title
        }
        button.image = Self.menuBarImage(snapshot: snapshot, listeningPortCount: model.listeningPorts.count)
        button.toolTip = tooltip
        button.setAccessibilityLabel(LocalizedCopy.text("MacFan thermal status"))
        button.setAccessibilityValue(accessibility)
    }

    private static func menuBarImage(snapshot: ThermalSnapshot, listeningPortCount: Int) -> NSImage {
        let state = IslandEngine.State.live(
            snapshot: snapshot,
            memoryPressure: nil,
            thermalStateRaw: ProcessInfo.processInfo.thermalState.rawValue,
            listeningPortCount: listeningPortCount
        )
        let image = IslandImage.nsImage(from: IslandEngine.render(state, frame: 0), pointScale: 1)
        image.size = NSSize(width: 28, height: 16)
        image.isTemplate = false
        return image
    }

    private func refreshPopoverLocaleIfShown() {
        guard popover.isShown else { return }
        popover.contentViewController = makePopoverContent()
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        // Built on demand and torn down on close, so the SwiftUI hierarchy
        // does not keep re-rendering on telemetry ticks while hidden.
        if popover.contentViewController == nil {
            popover.contentViewController = makePopoverContent()
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        model.surfaceDidShow(.popover)
    }
}

extension StatusItemController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        model.surfaceDidHide(.popover)
    }
}
