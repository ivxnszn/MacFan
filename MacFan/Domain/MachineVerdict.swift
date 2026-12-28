import Foundation

/// Two sentences: how the Mac is doing, and why. Both are
/// built only from readings, so an unknown stays unsaid.
struct MachineVerdict: Equatable, Sendable {
    let title: String
    let reason: String

    init(title: String, reason: String) { (self.title, self.reason) = (title, reason) }

    init(
        mood: PixelMood,
        thermalPressure: Bool,
        averageFanRPM: Double?,
        hasFans: Bool,
        heating: ProjectEnergyGroup?,
        systemWatts: Double?,
        change: String? = nil
    ) {
        guard mood != .silent else {
            title = LocalizedCopy.text("Sensor silent.")
            reason = LocalizedCopy.text("No temperature reading. Nothing is estimated.")
            return
        }

        title = switch mood {
        case .critical: LocalizedCopy.text(thermalPressure ? "Slowed by macOS." : "Very hot.")
        case .hot: LocalizedCopy.text("Running hot.")
        case .working: LocalizedCopy.text("Warm, but normal.")
        case .cool, .silent: LocalizedCopy.text("All good.")
        }

        var sentences: [String] = []
        if mood != .cool, let heating, let watts = heating.watts, watts >= ProjectEnergyGrouping.visibleWatts {
            if let systemWatts, systemWatts > 0, watts / systemWatts >= 0.1, watts <= systemWatts {
                sentences.append(LocalizedCopy.format("%@ uses %d%% of the power.", heating.project, Int((watts / systemWatts * 100).rounded())))
            } else {
                sentences.append(LocalizedCopy.format("%@ uses the most power.", heating.project))
            }
        }
        // The fans have their own line. What moves says more, when it moves.
        // It stays on one line: "+4° in" alone at the end of one says nothing.
        sentences.append(change.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") + "." } ?? Self.fanSentence(averageFanRPM, hasFans: hasFans))
        reason = sentences.joined(separator: " ")
    }

    /// The same two sentences for a recorded moment. Who asked for the heat was
    /// written down every minute; where it was not, that is what is said.
    init(past celsius: Double?, moment: Moment?, wasSlowed: Bool) {
        let mood = PixelMood.current(cpuCelsius: celsius, thermalPressure: wasSlowed)
        title = switch mood {
        case .silent: LocalizedCopy.text("Nothing recorded.")
        case .cool: LocalizedCopy.text("It was cool.")
        case .working: LocalizedCopy.text("It was warm.")
        case .hot: LocalizedCopy.text("It was running hot.")
        case .critical: LocalizedCopy.text(wasSlowed ? "macOS was slowing it." : "It was very hot.")
        }
        guard mood != .silent, let moment else {
            reason = LocalizedCopy.text("No project was recorded then.")
            return
        }
        guard let first = moment.projects.first else {
            reason = LocalizedCopy.text("No project stood out.")
            return
        }
        reason = if let watts = moment.watts, watts >= first.watts {
            LocalizedCopy.format("%@ was using %@ of %@.", first.name, Readout.watts(first.watts, digits: 0), Readout.watts(watts, digits: 0))
        } else {
            LocalizedCopy.format("%@ was using %@.", first.name, Readout.watts(first.watts, digits: 0))
        }
    }

    private static func fanSentence(_ rpm: Double?, hasFans: Bool) -> String {
        guard hasFans, let rpm else { return LocalizedCopy.text("This Mac reports no fan.") }
        return rpm < 1
            ? LocalizedCopy.text("Fans stopped.")
            : LocalizedCopy.format("Fans at %@ RPM.", rpm.formatted(.number.precision(.fractionLength(0)).locale(LocalizedCopy.locale)))
    }
}
