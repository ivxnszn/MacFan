import AppKit
import SwiftUI

enum IslandImage {
    static func cgImage(from bitmap: IslandEngine.Bitmap) -> CGImage? {
        let width = bitmap.width
        let height = bitmap.height
        let data = Data(bitmap.pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    static func nsImage(from bitmap: IslandEngine.Bitmap, pointScale: Int = IslandEngine.pixelScale) -> NSImage {
        guard let cgImage = cgImage(from: bitmap) else {
            return NSImage(size: NSSize(width: bitmap.width * pointScale, height: bitmap.height * pointScale))
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: bitmap.width * pointScale, height: bitmap.height * pointScale))
        image.cacheMode = .never
        return image
    }
}

struct IslandCanvas: View {
    let state: IslandEngine.State
    var animated: Bool
    var displayHeight: CGFloat = CGFloat(IslandEngine.height * IslandEngine.pixelScale)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mood = 0
    @State private var typed = ""
    @State private var keyboardNotice = false

    var body: some View {
        let motionOff = reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || !animated
        TimelineView(.animation(minimumInterval: motionOff ? 60 : 0.125, paused: motionOff)) { context in
            let frame = motionOff ? 0 : Int(context.date.timeIntervalSinceReferenceDate * 8)
            islandImage(frame: frame)
                .frame(
                    width: CGFloat(IslandEngine.width * IslandEngine.pixelScale),
                    height: displayHeight
                )
                .clipped()
                .accessibilityLabel(accessibilityText)
                .overlay(alignment: .bottom) {
                    if IslandSecrets.isElevenEleven(context.date) || keyboardNotice || IslandSecrets.matchesKeyboardCode(typed) {
                        Text("The salamander noticed.")
                            .macFanCaption()
                            .foregroundStyle(Color.macFanSecondary)
                            .padding(.bottom, 4)
                            .accessibilityHidden(true)
                    }
                }
                .onTapGesture {
                    mood = IslandSecrets.nextMood(mood)
                    IslandEncounterJournal.record("salamander")
                }
                .focusable()
                .onReceive(NotificationCenter.default.publisher(for: .macFanSalamanderNoticed)) { _ in
                    keyboardNotice = true
                    mood = 2
                }
                .onKeyPress { press in
                    let letters = press.characters.filter(\.isLetter)
                    guard !letters.isEmpty else { return .ignored }
                    typed.append(contentsOf: letters)
                    if typed.count > 16 { typed.removeFirst(typed.count - 16) }
                    if IslandSecrets.consumeKeyboardCode(&typed) {
                        IslandEncounterJournal.record("keyboard")
                        mood = 2
                        keyboardNotice = true
                    }
                    return .handled
                }
        }
    }

    @ViewBuilder
    private func islandImage(frame: Int) -> some View {
        if let cgImage = IslandImage.cgImage(from: IslandEngine.render(drawnState, frame: frame)) {
            Image(decorative: cgImage, scale: 1)
                .interpolation(.none)
                .resizable()
        } else {
            Color.clear
        }
    }

    private var drawnState: IslandEngine.State {
        var drawn = state
        drawn.salamanderMood = mood
        return drawn
    }

    private var accessibilityText: String {
        if state.stale || state.cpuCelsius == nil {
            return "Island unavailable, sensor silent or reading stale"
        }
        let temp = Int((state.cpuCelsius ?? 0).rounded())
        let pressure = state.thermalPressure ? "macOS reports thermal pressure" : "no thermal pressure reported"
        return "Volcanic island, CPU \(temp) degrees, \(pressure)"
    }
}

extension IslandEngine.State {
    static func live(
        snapshot: ThermalSnapshot,
        memoryPressure: Double?,
        thermalStateRaw: Int?,
        listeningPortCount: Int? = nil
    ) -> IslandEngine.State {
        let fans = snapshot.fans
        let rpm = fans.isEmpty ? nil : fans.map(\.actualRPM).reduce(0, +) / Double(fans.count)
        let maxRPM = fans.map(\.maximumRPM).max()
        let stale = snapshot.displayTemperature == nil
        return IslandEngine.State(
            cpuCelsius: snapshot.displayTemperature?.celsius,
            fanRPM: rpm,
            fanMaximumRPM: maxRPM,
            memoryPressure: memoryPressure,
            listeningPortCount: listeningPortCount,
            thermalPressure: ThermalStatusCopy.reportsPressure(thermalStateRaw: thermalStateRaw),
            stale: stale,
            hasFan: !fans.isEmpty,
            salamanderMood: 0
        )
    }
}
