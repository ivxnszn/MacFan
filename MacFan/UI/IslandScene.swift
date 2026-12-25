import SwiftUI

/// The island with its two sentences: how this Mac is doing, and why. The
/// popover and the dashboard open on the same scene, so they cannot disagree.
struct IslandScene: View {
    @EnvironmentObject private var thermal: ThermalLiveState
    @EnvironmentObject private var coder: CoderLiveState
    @EnvironmentObject private var settings: AppSettings
    let memoryPercent: Double?
    let identifier: String
    /// Sky removed from the top, for surfaces with less height to give.
    var croppedSky: CGFloat = 0

    var body: some View {
        let theme = PixelTheme(mood: thermal.mood)
        let verdict = MachineVerdict(
            mood: thermal.mood,
            thermalPressure: thermal.isUnderPressure,
            averageFanRPM: thermal.snapshot.averageActualRPM,
            hasFans: !thermal.snapshot.fans.isEmpty,
            heating: ProjectEnergyGrouping.heating(coder.projectEnergy, limit: 1).first,
            systemWatts: coder.systemWatts
        )
        IslandCanvas(state: .live(thermal: thermal, memoryPercent: memoryPercent, listeningPortCount: coder.listeningPorts.count))
            .frame(height: IslandCanvas.height - croppedSky, alignment: .bottom)
            .clipped()
            .accessibilityIdentifier("\(identifier)-island")
            .overlay(alignment: .topLeading) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verdict.title)
                            .font(.pixel(28))
                            .foregroundStyle(theme.bright)
                            .accessibilityIdentifier("\(identifier)-verdict")
                        Text(verdict.reason)
                            .macFanCallout()
                            .foregroundStyle(theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // With the sky cropped the crater stands beside the sentences.
                    .frame(maxWidth: croppedSky > 0 ? 250 : 340, alignment: .leading)
                    Spacer(minLength: 0)
                    Text(thermal.measuredCPUCelsius.map(settings.temperatureUnit.degrees) ?? "—")
                        .font(.pixel(65))
                        .foregroundStyle(theme.bright)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.top, -10)
                        .accessibilityLabel(LocalizedCopy.text("CPU temperature"))
                        .accessibilityValue(thermal.measuredCPUCelsius.map(settings.temperatureUnit.degreesWithUnit) ?? LocalizedCopy.text("Unavailable"))
                        .accessibilityIdentifier("\(identifier)-temperature")
                }
                .padding(14)
                .allowsHitTesting(false)
            }
    }
}
