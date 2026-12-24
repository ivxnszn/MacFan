import AppKit
import SwiftUI

enum IslandImage {
    static func nsImage(from bitmap: IslandEngine.Bitmap, pointScale: Int = IslandEngine.pixelScale) -> NSImage {
        let width = bitmap.width
        let height = bitmap.height
        let data = Data(bitmap.pixels)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(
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
              ) else {
            return NSImage(size: NSSize(width: width * pointScale, height: height * pointScale))
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: width * pointScale, height: height * pointScale))
        image.cacheMode = .never
        return image
    }
}

struct IslandCanvas: View {
    let state: IslandEngine.State
    var animated: Bool
    var displayHeight: CGFloat = CGFloat(IslandEngine.height * IslandEngine.pixelScale)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motionOff = reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || !animated
        TimelineView(.animation(minimumInterval: motionOff ? 60 : 0.125, paused: motionOff)) { context in
            let frame = motionOff ? 0 : Int(context.date.timeIntervalSinceReferenceDate * 8)
            let image = IslandImage.nsImage(from: IslandEngine.render(state, frame: frame))
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .frame(
                    width: CGFloat(IslandEngine.width * IslandEngine.pixelScale),
                    height: displayHeight
                )
                .clipped()
                .accessibilityLabel(accessibilityText)
        }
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
