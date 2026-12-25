import Foundation

/// The two sentences over the island: how the Mac is doing, and why. Both are
/// built only from readings, so an unknown stays unsaid.
struct MachineVerdict: Equatable, Sendable {
    let title: String
    let reason: String

    init(
        mood: PixelMood,
        thermalPressure: Bool,
        averageFanRPM: Double?,
        hasFans: Bool,
        heating: ProjectEnergyGroup?,
        systemWatts: Double?
    ) {
        guard mood != .silent else {
            title = LocalizedCopy.text("Sensor silent.")
            reason = LocalizedCopy.text("No temperature reading. Nothing is estimated.")
            return
        }

        title = switch mood {
        case .critical: LocalizedCopy.text(thermalPressure ? "Slowed by macOS." : "Very hot.")
        case .hot: LocalizedCopy.text("Running hot.")
        case .working: LocalizedCopy.text("Hard at work.")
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
        sentences.append(Self.fanSentence(averageFanRPM, hasFans: hasFans))
        reason = sentences.joined(separator: " ")
    }

    private static func fanSentence(_ rpm: Double?, hasFans: Bool) -> String {
        guard hasFans, let rpm else { return LocalizedCopy.text("This Mac reports no fan.") }
        return rpm < 1
            ? LocalizedCopy.text("Fans stopped.")
            : LocalizedCopy.format("Fans at %@ RPM.", rpm.formatted(.number.precision(.fractionLength(0)).locale(LocalizedCopy.locale)))
    }
}
