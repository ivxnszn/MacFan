import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders one PNG per mood for documentation and review. Not part of the app.
//   swiftc -parse-as-library -o /tmp/render-island Scripts/render-island.swift \
//     MacFan/Domain/{IslandEngine,IslandSprites,PixelPalette}.swift
//   /tmp/render-island docs/screenshots

@main
enum RenderIsland {
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "docs/screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let moods: [(String, IslandEngine.State)] = [
            ("cool", .previewCool), ("working", .previewWarm), ("hot", .previewHot),
            ("throttled", .previewThrottled), ("silent", .previewMute)
        ]
        for (name, state) in moods {
            let url = output.appendingPathComponent("island-\(name).png")
            try write(IslandEngine.render(state), to: url)
            print(url.path)
        }
    }

    private static func write(_ bitmap: IslandEngine.Bitmap, to url: URL) throws {
        let scale = 4, width = bitmap.width * scale, height = bitmap.height * scale
        guard let source = CGDataProvider(data: Data(bitmap.pixels) as CFData),
              let image = CGImage(
                  width: bitmap.width, height: bitmap.height, bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: bitmap.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, scaled, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}
