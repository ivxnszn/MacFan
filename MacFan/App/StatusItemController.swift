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
    private var fanFrame = 0
    private static let fanImages = IslandSprites.fan.indices.map(IslandImage.menuBarFan(frame:))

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

    /// A menu-bar app opens without a window. The first time, it shows where it lives.
    func introduceOnce() {
        let key = "macfan.introduced"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard !popover.isShown else { return }
            NSApp.activate()
            showPopover()
        }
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
        button.image = Self.fanImages[0]
        button.imagePosition = .imageLeft
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.setAccessibilityLabel(LocalizedCopy.text("MacFan thermal status"))
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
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
        // One position per reading, only while the fans turn. The menu bar
        // shows life without owning a timer.
        model.thermal.$measurementSerial
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.turnFan() }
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
            "MacFan · %@ · %@ · %@ · Option-click for a 10-minute Cool Burst",
            temperature, mode.uiTitle, capability.title
        )
        let accessibility = LocalizedCopy.format("%@, %@ mode, %@", temperature, mode.uiTitle, capability.title)
        if title != lastStatusTitle {
            lastStatusTitle = title
            button.title = title
        }
        button.toolTip = tooltip
        button.setAccessibilityLabel(LocalizedCopy.text("MacFan thermal status"))
        button.setAccessibilityValue(accessibility)
    }

    private func turnFan() {
        guard (model.snapshot.averageActualRPM ?? 0) >= 1 else { return }
        fanFrame = (fanFrame + 1) % Self.fanImages.count
        statusItem.button?.image = Self.fanImages[fanFrame]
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
        popover.contentSize = PopoverView.size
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
