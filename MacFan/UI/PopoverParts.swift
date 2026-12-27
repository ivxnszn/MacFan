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

/// CPU, GPU, memory and the power of the whole Mac.
struct VitalsBlock: View {
    enum Layout { case columns, grid, lines }

    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    let vitals: PopoverVitals?
    let layout: Layout
    let actions: PopoverActions

    var body: some View {
        let all = Vital.all(vitals, watts: coder.systemWatts)
        Button { actions.showDashboard(.machine) } label: {
            Group {
                switch layout {
                case .columns:
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(all) { vital in
                            column(vital)
                            if vital.id != "power" { Spacer(minLength: 6) }
                        }
                    }
                case .grid:
                    Grid(horizontalSpacing: 28, verticalSpacing: 0) {
                        GridRow { cell(all[0]); cell(all[1]) }
                        GridRow { cell(all[2]); cell(all[3]) }
                    }
                case .lines:
                    VStack(spacing: 0) { ForEach(all) { VitalLine(vital: $0) } }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .help(LocalizedCopy.text("Open live System metrics"))
        .accessibilityIdentifier("popover-vitals")
    }

    private func column(_ vital: Vital) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(vital.value ?? "—").font(PixelFace.jersey25.font(41)).trimmedToCapitals(.jersey25, 41)
                if vital.value != nil { Text(vital.unit).font(PixelFace.jersey10.font(28)).trimmedToCapitals(.jersey10, 28) }
            }
            .foregroundStyle(theme.ink)
            Text(vital.name).font(.system(size: 13)).foregroundStyle(theme.label)
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private func cell(_ vital: Vital) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(vital.name).font(.system(size: 14)).foregroundStyle(theme.label)
            Spacer(minLength: 4)
            Text(vital.value ?? "—").font(PixelFace.geist.font(39.5)).trimmedToCapitals(.geist, 39.5).foregroundStyle(theme.ink)
            if vital.value != nil { Text(vital.unit).font(PixelFace.geist.font(13)).foregroundStyle(theme.label) }
        }
        .lineLimit(1)
        .frame(height: 46)
        .overlay(alignment: .bottom) { theme.track.frame(height: 2) }
        .accessibilityElement(children: .combine)
    }
}

/// One value, its last ten minutes, and its name.
private struct VitalLine: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let vital: Vital

    var body: some View {
        LineRow(name: vital.name, value: vital.value ?? "—", unit: vital.value == nil ? "" : vital.unit) {
            let series = thermal.vitalsTrail.series(vital.series)
            StepCurve(values: series, ceiling: vital.top(of: series))
        }
        .accessibilityElement(children: .combine)
    }
}

/// The curve alone, for the preview of the style.
struct VitalStrip: View {
    @Environment(ThermalLiveState.self) private var thermal
    let line: Int

    var body: some View {
        let vital = Vital.all(nil, watts: nil)[line], series = thermal.vitalsTrail.series(vital.series)
        StepCurve(values: series, ceiling: vital.top(of: series)).frame(height: 11)
    }
}

/// The row every value of the Lines style shares.
struct LineRow<Middle: View>: View {
    @Environment(\.pixelTheme) private var theme
    let name: String
    let value: String
    let unit: String
    /// A word in the place of a figure, such as "Stopped", stays quiet.
    var isWord = false
    @ViewBuilder let middle: Middle

    var body: some View {
        HStack(spacing: 12) {
            Text(name)
                .font(.system(size: 14))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 118, alignment: .leading)
            // Room for "5 220 tr/min" on the right of the narrowest row.
            middle.frame(width: 88, height: 24)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if isWord {
                    Text(value).font(.system(size: 15)).foregroundStyle(theme.label)
                } else {
                    Text(value).font(PixelFace.geist.font(39.5)).trimmedToCapitals(.geist, 39.5).foregroundStyle(theme.ink)
                }
                if !unit.isEmpty { Text(unit).font(.system(size: 13)).foregroundStyle(theme.label) }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .frame(height: 43)
    }
}

/// A small curve in square steps. A column without a reading stays empty.
private struct StepCurve: View {
    let values: [Double?]
    let ceiling: Double
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        Canvas { context, size in
            let steps = 8, unit = size.height / CGFloat(steps), width = size.width / CGFloat(max(1, values.count))
            var path = Path()
            for (column, value) in values.enumerated() {
                guard let value else { continue }
                let height = max(1, min(steps, Int((value / max(ceiling, 0.001) * Double(steps)).rounded())))
                path.addRect(CGRect(x: CGFloat(column) * width, y: size.height - CGFloat(height) * unit, width: width, height: CGFloat(height) * unit))
            }
            context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(theme.track))
            context.fill(path, with: .color(theme.accent))
        }
        .accessibilityHidden(true)
    }
}

/// The three projects or apps that draw the most power.
struct HeatingBlock: View {
    @Environment(CoderLiveState.self) private var coder
    @Environment(\.pixelTheme) private var theme
    var rowHeight: CGFloat = 28

    var body: some View {
        let heating = ProjectEnergyGrouping.heating(coder.projectEnergy, limit: 3)
        VStack(spacing: 0) {
            if heating.isEmpty {
                Text(LocalizedCopy.text(coder.projectEnergy.contains { $0.watts != nil } ? "Nothing stands out." : "Measuring…"))
                    .font(.system(size: 14))
                    .foregroundStyle(theme.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: rowHeight)
                    .padding(.horizontal, theme.style == .lines ? 20 : 0)
            }
            ForEach(heating) { group in
                row(group, share: ProjectEnergyGrouping.share(of: group, among: heating, systemWatts: coder.systemWatts))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(LocalizedCopy.text("Who is heating"))
    }

    private func row(_ group: ProjectEnergyGroup, share: Double) -> some View {
        HStack(spacing: 10) {
            Text(group.project)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: theme.style == .horizon ? 130 : nil, alignment: .leading)
                .layoutPriority(1)
            middle(share)
            watts(group.watts ?? 0)
        }
        .frame(height: rowHeight)
        .padding(.horizontal, theme.style == .lines ? 20 : 0)
        .background(alignment: .leading) {
            if theme.style == .lines {
                GeometryReader { proxy in theme.track.frame(width: proxy.size.width * share) }
            }
        }
        .help(group.topProcess == group.project ? group.project : "\(group.project) · \(group.topProcess)")
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func middle(_ share: Double) -> some View {
        switch theme.style {
        case .horizon:
            BlockBar(share: share).frame(maxWidth: .infinity)
        case .paper:
            Canvas { context, size in
                var dots = Path()
                for x in stride(from: 0, to: size.width, by: 8) { dots.addRect(CGRect(x: x, y: 0, width: 2, height: 2)) }
                context.fill(dots, with: .color(theme.track))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 2)
            .padding(.top, 10)
            .accessibilityHidden(true)
        case .pocket, .lines:
            Spacer(minLength: 0)
        }
    }

    private func watts(_ value: Double) -> some View {
        let isJersey = theme.style == .horizon || theme.style == .pocket
        let face = isJersey ? PixelFace.jersey10 : .geist, size: CGFloat = isJersey ? 37.3 : 26
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(Readout.decimal(value)).font(face.font(size)).trimmedToCapitals(face, size).foregroundStyle(theme.ink)
            Text(verbatim: "W").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.label)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// A share in blocks of two pixels.
private struct BlockBar: View {
    let share: Double
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        Canvas { context, size in
            var blocks = Path()
            let length = size.width * share
            for x in stride(from: 0, to: max(3, length), by: 9) {
                blocks.addRect(CGRect(x: x, y: 0, width: min(6, max(3, length - x)), height: size.height))
            }
            context.fill(blocks, with: .color(theme.accent))
        }
        .frame(height: 9)
        .accessibilityHidden(true)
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
            if (1...2).contains(coder.listeningPorts.count) { row(showing: 2, named: true) }
            ForEach([4, 3, 2], id: \.self) { row(showing: $0) }
        }
        .frame(height: 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("popover-ports")
    }

    private func row(showing count: Int, named: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(LocalizedCopy.text("Open ports")).font(.system(size: 14)).foregroundStyle(theme.label).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            if coder.listeningPorts.isEmpty {
                Text(LocalizedCopy.text("none")).font(.system(size: 14)).foregroundStyle(theme.label)
            }
            ForEach(coder.listeningPorts.prefix(count)) { port in
                Button { open(port) } label: { chip(named ? ":\(port.port) \(port.owner)" : ":\(port.port)") }
                    .buttonStyle(PopoverButtonStyle(role: .quiet))
                    .help(port.opensInBrowser
                        ? LocalizedCopy.format("%@ · open in the browser", port.owner)
                        : LocalizedCopy.format("%@ · show in Machine", port.owner))
                    .accessibilityLabel(LocalizedCopy.format("Port %@, %@", String(port.port), port.owner))
            }
            if coder.listeningPorts.count > count {
                Button { actions.showDashboard(.machine) } label: { chip("+\(coder.listeningPorts.count - count)") }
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
            .padding(.horizontal, 6)
            .frame(height: 24)
            .fixedSize()
    }

    private func open(_ port: ListeningPort) {
        guard port.opensInBrowser, let url = URL(string: "http://localhost:\(port.port)") else {
            actions.showDashboard(.machine)
            return
        }
        NSWorkspace.shared.open(url)
    }
}

/// The speed of each fan, who decides it, and the gauge that can change it.
struct FansBlock: View {
    enum Layout { case columns, rows, lines }

    @Environment(ThermalLiveState.self) private var thermal
    @Environment(\.pixelTheme) private var theme
    let layout: Layout

    var body: some View {
        let fans = thermal.snapshot.fans
        if fans.isEmpty, thermal.mayHaveFans {
            // The first reading is on its way.
            Color.clear.frame(height: 24)
        } else if fans.isEmpty {
            Text(LocalizedCopy.text("This Mac reports no fan."))
                .font(.system(size: 14))
                .foregroundStyle(theme.label)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 24)
        } else {
            switch layout {
            case .columns:
                VStack(alignment: .leading, spacing: 10) {
                    if fans.count > 2 {
                        rows(fans)
                        FanNote()
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            ForEach(fans) { fan in spoken(column(fan), fan) }
                            Spacer(minLength: 0)
                            FanNote().multilineTextAlignment(.trailing).padding(.top, 1)
                        }
                    }
                    FanGauge()
                }
            case .rows:
                rows(fans)
            case .lines:
                VStack(spacing: 0) {
                    ForEach(fans) { fan in
                        spoken(LineRow(name: fan.name, value: speed(fan), unit: fan.actualRPM < 1 ? "" : LocalizedCopy.text("RPM"), isWord: fan.actualRPM < 1) {
                            PixelBar(fraction: fan.share, tint: theme.accent, track: theme.track, height: 8)
                        }, fan)
                    }
                }
            }
        }
    }

    private func speed(_ fan: FanReading) -> String {
        fan.actualRPM < 1
            ? LocalizedCopy.text("Stopped")
            : fan.actualRPM.formatted(.number.precision(.fractionLength(0)).locale(LocalizedCopy.locale))
    }

    private var figures: (face: PixelFace, size: CGFloat) {
        theme.style == .horizon || theme.style == .pocket ? (.jersey10, 37.3) : (.geist, 26)
    }

    private func figure(_ fan: FanReading) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if fan.actualRPM < 1 {
                // Most Macs stop their fans when they are cool. It is no news.
                Text(speed(fan)).font(.system(size: 15)).foregroundStyle(theme.label)
            } else {
                Text(speed(fan)).font(figures.face.font(figures.size)).trimmedToCapitals(figures.face, figures.size).foregroundStyle(theme.ink)
                Text(LocalizedCopy.text("RPM")).font(.system(size: 12)).foregroundStyle(theme.label)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minHeight: 18, alignment: .bottom)
    }

    private func column(_ fan: FanReading) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            figure(fan)
            Text(fan.name).font(.system(size: 12)).foregroundStyle(theme.label).lineLimit(1)
        }
    }

    private func rows(_ fans: [FanReading]) -> some View {
        VStack(spacing: 0) { ForEach(fans) { fan in spoken(row(fan), fan) } }
    }

    private func row(_ fan: FanReading) -> some View {
        HStack {
            Text(fan.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
            Spacer(minLength: 8)
            figure(fan)
        }
        .frame(height: 28)
    }

    private func spoken(_ view: some View, _ fan: FanReading) -> some View {
        view
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(fan.name)
            .accessibilityValue(fan.actualRPM < 1 ? LocalizedCopy.text("Stopped") : Readout.rpm(fan.actualRPM))
            .accessibilityIdentifier("popover-fan-\(fan.id)")
    }
}

/// The fans of Horizon and Paper. Without the details the handle stays, once
/// the owner has unlocked it.
struct FansArea: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if settings.showPopoverFanBank {
            FansBlock(layout: .columns)
        } else if thermal.mayHaveFans {
            VStack(alignment: .leading, spacing: 10) {
                FanNote()
                if control.letsOwnerSetSpeed { FanGauge() }
            }
        }
    }
}

/// Who decides the speed of the fans, in a few words.
struct FanNote: View {
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            if control.pendingMode != nil { ProgressView().controlSize(.mini) }
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(theme.label)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .help([control.capability.detail, control.capability.howToFix].filter { !$0.isEmpty }.joined(separator: " "))
                .accessibilityIdentifier("popover-control-status")
        }
    }

    private var text: String {
        let unit = settings.temperatureUnit
        if let pending = control.pendingMode { return LocalizedCopy.format("Applying %@…", pending.uiTitle) }
        if control.coolBurstUntil != nil { return LocalizedCopy.text("Full speed") }
        if control.keepCoolWaitsForHeat {
            return LocalizedCopy.format("Keep cool steps in at %@", unit.degreesWithUnit(SmartBoostPolicy.comfort.triggerCelsius))
        }
        guard control.capability == .ready else { return control.capability.title }
        switch control.activeMode {
        case .system: return LocalizedCopy.text("macOS decides")
        case .smartBoost:
            return control.smartBoostStatus == .boosting
                ? LocalizedCopy.text("Full speed until it cools")
                : LocalizedCopy.format("Speeds up from %@", unit.degreesWithUnit(control.smartBoostPolicy.triggerCelsius))
        case .max: return LocalizedCopy.text("Full speed")
        case .expert: return LocalizedCopy.text(control.expertUsesCurve ? "Your curve" : "Your speed")
        }
    }
}

/// How the temperature moved, in the words of `TrendCopy`.
struct TrendText: View {
    @Environment(ThermalLiveState.self) private var thermal
    @Environment(ControlLiveState.self) private var control
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme

    var body: some View {
        Text(TrendCopy(thermal: thermal, control: control, unit: settings.temperatureUnit).text)
            .font(.system(size: 13))
            .monospacedDigit()
            .foregroundStyle(theme.label)
            .lineLimit(1)
    }
}
