import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders deterministic island previews for visual review. Not part of the app.

@main
enum RenderIsland {
    static func main() throws {
        let output = CommandLine.arguments.dropFirst().first ?? "docs/island-preview"
        try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
        let frames: [(String, IslandEngine.State)] = [
            ("cool", .previewCool),
            ("warm", .previewWarm),
            ("hot-pressure", .previewHot),
            ("mute", .previewMute)
        ]
        for (name, state) in frames {
            let bitmap = IslandEngine.render(state, frame: 2)
            let url = URL(fileURLWithPath: output).appendingPathComponent("island-\(name).png")
            try writePNG(bitmap, scale: IslandEngine.pixelScale, to: url)
            print(url.path)
        }
    }

    static func writePNG(_ bitmap: IslandEngine.Bitmap, scale: Int, to url: URL) throws {
        let width = bitmap.width * scale
        let height = bitmap.height * scale
        var scaled = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let source = ((y / scale) * bitmap.width + (x / scale)) * 4
                let dest = (y * width + x) * 4
                scaled[dest] = bitmap.pixels[source]
                scaled[dest + 1] = bitmap.pixels[source + 1]
                scaled[dest + 2] = bitmap.pixels[source + 2]
                scaled[dest + 3] = 255
            }
        }
        let data = Data(scaled)
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(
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
              ),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else {
            throw NSError(domain: "IslandRender", code: 1)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "IslandRender", code: 2)
        }
    }
}
