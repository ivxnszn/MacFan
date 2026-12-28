import SwiftUI

/// Everything the app can do or show, by name. It never skips a question the
/// buttons would have asked.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(CoderLiveState.self) private var coder
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    @State private var query = ""
    @State private var chosen = 0
    @FocusState private var isTyping: Bool

    private struct Command: Identifiable {
        let id: String
        let title: String
        let detail: String
        let action: @MainActor () -> Void
    }

    var body: some View {
        let found = Array(CommandSearch.rank(commands, for: query) { "\($0.title) \($0.detail)" }.prefix(9))
        ZStack(alignment: .top) {
            theme.ground.opacity(0.72)
                .contentShape(Rectangle())
                .onTapGesture { router.isPaletteOpen = false }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                TextField("", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .foregroundStyle(theme.ink)
                    .overlay(alignment: .leading) {
                        if query.isEmpty {
                            Text(LocalizedCopy.text("A mode, a page, a port, a sensor…")).font(.system(size: 20)).foregroundStyle(theme.label).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .focused($isTyping)
                    .onSubmit { run(found) }
                    .onKeyPress(.downArrow) { move(1, found.count) }
                    .onKeyPress(.upArrow) { move(-1, found.count) }
                    .accessibilityLabel(LocalizedCopy.text("Search"))
                    .accessibilityIdentifier("palette-search")
                    .padding(.horizontal, 20)
                    .frame(height: 56)
                theme.ink.frame(height: 2)
                VStack(spacing: 0) {
                    if found.isEmpty { Remark(LocalizedCopy.text("Nothing has this name.")).padding(20) }
                    ForEach(Array(found.enumerated()), id: \.element.id) { index, command in
                        Button { perform(command) } label: {
                            HStack(spacing: 12) {
                                Text(command.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                                Spacer(minLength: 8)
                                Text(command.detail).font(.system(size: 13)).monospacedDigit().foregroundStyle(theme.label)
                            }
                            .lineLimit(1)
                            .padding(.horizontal, 20)
                            .frame(height: 36)
                            .background(index == chosen ? theme.track : .clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { if $0 { chosen = index } }
                        .accessibilityAddTraits(index == chosen ? .isSelected : [])
                        .accessibilityIdentifier("palette-\(command.id)")
                    }
                }
                .padding(.vertical, found.isEmpty ? 0 : 8)
            }
            .frame(width: 560)
            .background(theme.ground)
            .overlay { Rectangle().strokeBorder(theme.ink, lineWidth: 2) }
            .padding(.top, 96)
        }
        .task {
            // The field takes the keyboard only once it is in the window.
            isTyping = true
            try? await Task.sleep(for: .milliseconds(30))
            isTyping = true
        }
        .onChange(of: query) { chosen = 0 }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        guard count > 0 else { return .handled }
        chosen = (chosen + step + count) % count
        return .handled
    }

    private func run(_ found: [Command]) {
        guard found.indices.contains(chosen) else { return }
        perform(found[chosen])
    }

    private func perform(_ command: Command) {
        router.isPaletteOpen = false
        command.action()
        MacFanHaptics.tick()
    }

    private var commands: [Command] {
        let router = router, model = model, settings = settings, unit = settings.temperatureUnit
        var all: [Command] = []
        // Pages first: Return on an empty field must not start the fans.
        all += DashboardTab.allCases.enumerated().map { index, tab in
            Command(id: "page-\(tab.rawValue)", title: tab.title, detail: "⌘\(index + 1)") { router.selectedTab = tab }
        }
        if thermal.mayHaveFans || control.holdsFans {
            // Only what the buttons would accept, with the same warning.
            let isFree = control.capability.canAttemptControl && control.pendingMode == nil
            let warning = control.capability == .firmwareLimited ? LocalizedCopy.text("First time: brief full speed") : nil
            if control.coolBurstUntil != nil {
                all.append(Command(id: "cool-stop", title: LocalizedCopy.text("Stop cooling"), detail: LocalizedCopy.text("Fans")) { model.stopCoolBurst() })
            } else if isFree {
                all.append(Command(id: "cool", title: LocalizedCopy.text("Cool for 10 min"), detail: warning ?? LocalizedCopy.text("Fans")) { model.startCoolBurst() })
            }
            all += FanMode.dockOrder.filter { $0 == .system || isFree }.map { mode in
                Command(id: "mode-\(mode.rawValue)", title: mode.uiTitle, detail: mode == .system ? mode.subtitle : warning ?? mode.subtitle) { router.choose(mode, model: model) }
            }
            if !control.capability.canAttemptControl, control.capability != .monitoring {
                all.append(Command(id: "set-up", title: LocalizedCopy.text("Set up fan control"), detail: LocalizedCopy.text("Settings")) { SettingsOpener.show() })
            }
        }
        all += coder.listeningPorts.map { port in
            Command(id: "port-\(port.port)", title: LocalizedCopy.format("Port %@, %@", String(port.port), port.owner), detail: LocalizedCopy.text(port.opensInBrowser ? "Open" : "Projects")) {
                if !port.open() { router.selectedTab = .projects }
            }
        }
        all += HistoryRange.allCases.map { range in
            let thermal = thermal
            return Command(id: "range-\(range.rawValue)", title: LocalizedCopy.format("History, %@", Readout.duration(range.interval)), detail: LocalizedCopy.text("History")) {
                router.selectedTab = .history
                router.panorama.closeDay()
                thermal.selectedRange = range
            }
        }
        all += AppStyle.allCases.map { style in
            Command(id: "style-\(style.rawValue)", title: LocalizedCopy.format("Style %@", style.title), detail: settings.style == style ? LocalizedCopy.text("in use") : style.summary) { settings.style = style }
        }
        all.append(Command(id: "settings", title: LocalizedCopy.text("Settings"), detail: "⌘,") { SettingsOpener.show() })
        all += thermal.snapshot.sensors.sorted { $0.celsius > $1.celsius }.map { sensor in
            Command(id: "sensor-\(sensor.key)", title: sensor.name, detail: unit.degrees(sensor.celsius)) {
                router.selectedTab = .mac
                router.sensorKey = sensor.key
            }
        }
        return all
    }
}
