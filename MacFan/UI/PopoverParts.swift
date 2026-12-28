import SwiftUI

/// What the buttons of the popover lead to.
struct PopoverActions {
    let showDashboard: (DashboardTab?) -> Void
    let showSettings: () -> Void
    let quit: () -> Void
}

/// Host load, in the whole numbers the popover prints.
struct PopoverVitals: Equatable {
    let cpuPercent: Int
    let gpuPercent: Int?
    let memoryPercent: Int

    init(_ usage: SystemUsage) {
        cpuPercent = Int(usage.cpuTotalPercent.rounded())
        gpuPercent = usage.gpuPercent.map { Int($0.rounded()) }
        memoryPercent = Int(usage.memoryPercent.rounded())
    }
}

/// One reading with its name, in the order every style shows them.
struct Vital: Identifiable {
    let id: String
    let name: String
    let value: String?
    let unit: String
    let series: (VitalsTrail.Vitals) -> Double?
    /// The top of its curve, unless a reading goes higher.
    var ceiling = 100.0

    /// A curve that fills its own scale would look the same at 6 W and at 45 W.
    func top(of series: [Double?]) -> Double { max(ceiling, series.compactMap(\.self).max() ?? 0) }

    static func all(_ vitals: PopoverVitals?, watts: Double?) -> [Vital] {
        [
            Vital(id: "cpu", name: "CPU", value: vitals.map { "\($0.cpuPercent)" }, unit: "%", series: { $0.cpu }),
            Vital(id: "gpu", name: "GPU", value: vitals?.gpuPercent.map { "\($0)" }, unit: "%", series: { $0.gpu }),
            Vital(id: "memory", name: LocalizedCopy.text("Memory"), value: vitals.map { "\($0.memoryPercent)" }, unit: "%", series: { $0.memory }),
            Vital(id: "power", name: LocalizedCopy.text("Whole Mac"), value: watts.map { "\(Int($0.rounded()))" }, unit: "W", series: { $0.watts }, ceiling: 40)
        ]
    }
}

/// The three projects that draw the most power, now or at the moment under the
/// pointer. The height never changes, so nothing jumps.
struct HeatingBlock: View {
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let panorama: PanoramaModel
    private static let limit = 3, row: CGFloat = 28

    var body: some View {
        let isPast = panorama.cursor != nil
        let rows = isPast
            ? (panorama.moment?.projects ?? [])
            : ProjectEnergyGrouping.heating(coder.projectEnergy, limit: Self.limit).map { Moment.Share(name: $0.project, process: $0.topProcess, watts: $0.watts ?? 0) }
        let top = max(rows.map(\.watts).max() ?? 1, 1)
        VStack(spacing: 0) {
            if rows.isEmpty {
                let isMeasuring = !isPast && !coder.projectEnergy.contains { $0.watts != nil }
                Remark(isPast && panorama.moment == nil ? "—" : LocalizedCopy.text(isMeasuring ? "Measuring…" : "Nothing stands out.")).frame(height: Self.row)
            }
            ForEach(rows.prefix(Self.limit), id: \.name) { row in
                HStack(spacing: 12) {
                    Text(row.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    WattBar(watts: row.watts, top: top).frame(width: theme.style == .pocket ? 118 : 138)
                    Figure(Readout.decimal(row.watts), unit: "W").frame(width: 72, alignment: .trailing)
                }
                .frame(height: Self.row)
                .help(row.process == row.name ? row.name : "\(row.name) · \(row.process)")
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .frame(height: Self.row * CGFloat(Self.limit))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(LocalizedCopy.text("What is heating"))
    }
}

/// CPU, GPU, memory and power on one quiet line.
struct VitalsLine: View {
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let router: DashboardRouter
    let actions: PopoverActions

    var body: some View {
        let all = Vital.all(router.systemSession.usage.map(PopoverVitals.init), watts: coder.systemWatts)
        Button { actions.showDashboard(.mac) } label: {
            HStack(alignment: .top, spacing: 0) {
                ForEach(all) { vital in
                    VStack(alignment: .leading, spacing: 6) {
                        Figure(vital.value ?? "—", unit: vital.value == nil ? "" : vital.unit)
                        Text(vital.name).font(.system(size: 12)).foregroundStyle(theme.label).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(LocalizedCopy.text("Show every reading of this Mac"))
        .accessibilityIdentifier("popover-vitals")
    }
}

/// The local servers that are listening. One click opens the page.
struct PortsBlock: View {
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let actions: PopoverActions

    var body: some View {
        // As many as the row can hold. The last one tells how many are left.
        ViewThatFits(in: .horizontal) {
            ForEach([4, 3, 2, 1], id: \.self) { row(showing: $0) }
        }
        .frame(height: 28)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("popover-ports")
    }

    private func row(showing count: Int) -> some View {
        HStack(spacing: 4) {
            if coder.listeningPorts.isEmpty {
                Text(LocalizedCopy.text("No open port")).font(.system(size: 13)).foregroundStyle(theme.label).lineLimit(1).fixedSize()
            }
            ForEach(coder.listeningPorts.prefix(count)) { port in
                Button { if !port.open() { actions.showDashboard(.projects) } } label: { chip(":\(port.port)") }
                    .buttonStyle(PopoverButtonStyle(role: .quiet))
                    .help(port.opensInBrowser
                        ? LocalizedCopy.format("%@ · open in the browser", port.owner)
                        : LocalizedCopy.format("%@ · show in Projects", port.owner))
                    .accessibilityLabel(LocalizedCopy.format("Port %@, %@", String(port.port), port.owner))
            }
            if coder.listeningPorts.count > count {
                Button { actions.showDashboard(.projects) } label: { chip("+\(coder.listeningPorts.count - count)") }
                    .buttonStyle(PopoverButtonStyle(role: .quiet))
                    .help(LocalizedCopy.text("Show every open port"))
                    .accessibilityLabel(LocalizedCopy.text("Show every open port"))
            }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 7)
            .frame(height: 28)
            .fixedSize()
    }
}

/// The speed of the fans, who decides it, and the handle that can change it.
/// The dock and the popover share it.
struct FansLine: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    /// Of the popover or of the window.
    let prefix: String
    let noteIdentifier: String
    let pointed: FanMode?

    var body: some View {
        let fans = thermal.snapshot.fans, isStopped = !fans.isEmpty && fans.allSatisfy { $0.actualRPM < 1 }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: isStopped ? 4 : 8) {
                    if fans.isEmpty {
                        Text(verbatim: "—").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                    } else if fans.count > 2 {
                        Figure(Readout.grouped(thermal.snapshot.averageActualRPM ?? 0, step: 10), unit: LocalizedCopy.text("RPM"))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(LocalizedCopy.text("Fans"))
                            .accessibilityValue(Readout.rpm(thermal.snapshot.averageActualRPM ?? 0))
                            .accessibilityIdentifier("\(prefix)-fan-0")
                    } else {
                        ForEach(fans) { fan in
                            let isLast = fan.id == fans.last?.id
                            // Most Macs stop their fans when they are cool. It is no news.
                            if isStopped {
                                spoken(Text(LocalizedCopy.text(isLast && fans.count > 1 ? "stopped" : fans.count > 1 ? "Fans" : "Fan stopped")).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink), fan)
                            } else {
                                spoken(Figure(Readout.grouped(fan.actualRPM, step: 10), unit: isLast ? LocalizedCopy.text("RPM") : ""), fan)
                            }
                        }
                    }
                }
                .fixedSize()
                Spacer(minLength: 8)
                FanNote(identifier: noteIdentifier, pointed: pointed).multilineTextAlignment(.trailing)
            }
            .frame(height: 18)
            FanGauge().frame(height: FanGauge.height)
        }
    }

    private func spoken(_ view: some View, _ fan: FanReading) -> some View {
        view
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(fan.name)
            .accessibilityValue(fan.actualRPM < 1 ? LocalizedCopy.text("Stopped") : Readout.rpm(fan.actualRPM))
            .accessibilityIdentifier("\(prefix)-fan-\(fan.id)")
    }
}

/// Who decides the speed of the fans, in a few words. With the pointer on a
/// mode, what that mode would do.
struct FanNote: View {
    let identifier: String
    let pointed: FanMode?
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            if control.pendingMode != nil { ProgressView().controlSize(.mini) }
            // The longest that fits says it best.
            ViewThatFits(in: .horizontal) {
                ForEach(texts, id: \.self) { Text($0).lineLimit(1) }
            }
            .font(.system(size: 13))
            .foregroundStyle(theme.label)
            .help([control.capability.detail, control.capability.howToFix].filter { !$0.isEmpty }.joined(separator: " "))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(texts[0])
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier(identifier)
        }
    }

    private var texts: [String] {
        let trigger = settings.temperatureUnit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius)
        if let pending = control.pendingMode { return [LocalizedCopy.format("Applying %@…", pending.uiTitle)] }
        // The check is loud, so it is announced before the first press.
        let isAsking = pointed.map { $0 != .system }
        if control.capability == .firmwareLimited, control.coolBurstUntil == nil, isAsking ?? !control.keepCoolWaitsForHeat {
            return [LocalizedCopy.text("The first time, the fans run at full speed for a moment"), LocalizedCopy.text("First time: brief full speed"), LocalizedCopy.text("First time: loud")]
        }
        if let pointed, control.capability.canAttemptControl {
            switch pointed {
            case .system: return [LocalizedCopy.text("macOS decides")]
            case .smartBoost: return [LocalizedCopy.format("Speeds up from %@", trigger)]
            case .max: return [LocalizedCopy.text("Full speed, loud")]
            case .expert: return [LocalizedCopy.text("You set the speed")]
            }
        }
        if control.coolBurstUntil != nil { return [LocalizedCopy.text("Full speed")] }
        if control.keepCoolWaitsForHeat { return [LocalizedCopy.format("Smart steps in at %@", trigger)] }
        guard control.capability == .ready else { return [control.capability.title] }
        switch control.activeMode {
        case .system: return [LocalizedCopy.text("macOS decides")]
        case .smartBoost:
            return [control.smartBoostStatus == .boosting ? LocalizedCopy.text("Full speed until it cools") : LocalizedCopy.format("Speeds up from %@", trigger)]
        case .max: return [LocalizedCopy.text("Full speed")]
        case .expert where control.manualIsRaised: return [LocalizedCopy.text("Full speed until it cools")]
        case .expert: return [LocalizedCopy.text(control.expertUsesCurve ? "Your curve" : "Your speed")]
        }
    }
}
