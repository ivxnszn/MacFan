import Foundation

/// Deterministic pixel island. One décor pixel is two points. The engine has
/// no clock and no randomness: the caller supplies state and a frame index.
enum IslandEngine {
    static let width = 160
    static let height = 90
    static let pixelScale = 2

    struct State: Equatable, Sendable {
        var cpuCelsius: Double?
        var fanRPM: Double?
        var fanMaximumRPM: Double?
        var memoryPressure: Double?
        var listeningPortCount: Int?
        var thermalPressure: Bool
        var stale: Bool
        var hasFan: Bool
        var salamanderMood: Int

        static let previewCool = State(
            cpuCelsius: 48, fanRPM: 2_400, fanMaximumRPM: 6_800,
            memoryPressure: 0.28, listeningPortCount: 2,
            thermalPressure: false, stale: false, hasFan: true, salamanderMood: 0
        )
        static let previewWarm = State(
            cpuCelsius: 72, fanRPM: 4_200, fanMaximumRPM: 6_800,
            memoryPressure: 0.58, listeningPortCount: 4,
            thermalPressure: false, stale: false, hasFan: true, salamanderMood: 1
        )
        static let previewHot = State(
            cpuCelsius: 91, fanRPM: 6_400, fanMaximumRPM: 6_800,
            memoryPressure: 0.86, listeningPortCount: 6,
            thermalPressure: true, stale: false, hasFan: true, salamanderMood: 2
        )
        static let previewMute = State(
            cpuCelsius: nil, fanRPM: nil, fanMaximumRPM: nil,
            memoryPressure: nil, listeningPortCount: nil,
            thermalPressure: false, stale: true, hasFan: true, salamanderMood: 0
        )
    }

    struct Bitmap: Equatable, Sendable {
        var width: Int
        var height: Int
        var pixels: [UInt8]
    }

    static func render(_ state: State, frame: Int) -> Bitmap {
        var tone = [Double](repeating: 0.12, count: width * height)
        paintSky(&tone)
        paintSea(&tone, state: state, frame: frame)
        paintIsland(&tone)
        paintCrater(&tone, state: state, frame: frame)
        if state.hasFan { paintMill(&tone, state: state, frame: frame) }
        paintHouses(&tone, state: state)
        if state.thermalPressure { paintSmoke(&tone, frame: frame) }
        paintSalamander(&tone, state: state, frame: frame)
        return dither(tone, palette: palette(for: state))
    }

    private static func palette(for state: State) -> [(UInt8, UInt8, UInt8)] {
        let hex: [UInt32]
        if state.stale || state.cpuCelsius == nil {
            hex = [0x15161a, 0x343740, 0x666b76, 0xa6abb4, 0xeceef0]
        } else if let temp = state.cpuCelsius, temp >= 85 {
            hex = [0x2a0a14, 0x7d1226, 0xcf2f2b, 0xff8f5c, 0xffe6b0]
        } else if let temp = state.cpuCelsius, temp >= 70 {
            hex = [0x2a1410, 0x7a2f1a, 0xc9601f, 0xf5b04a, 0xfff0bf]
        } else if let temp = state.cpuCelsius, temp >= 58 {
            hex = [0x1b1434, 0x46306f, 0x8a55a0, 0xdfa3b4, 0xffeed6]
        } else {
            hex = [0x0d1730, 0x1f3f6e, 0x3f7fa8, 0x8fd0cf, 0xf3f7dc]
        }
        return hex.map { value in
            (UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff), UInt8(value & 0xff))
        }
    }

    private static let bayer8: [[Int]] = [
        [0, 32, 8, 40, 2, 34, 10, 42],
        [48, 16, 56, 24, 50, 18, 58, 26],
        [12, 44, 4, 36, 14, 46, 6, 38],
        [60, 28, 52, 20, 62, 30, 54, 22],
        [3, 35, 11, 43, 1, 33, 9, 41],
        [51, 19, 59, 27, 49, 17, 57, 25],
        [15, 47, 7, 39, 13, 45, 5, 37],
        [63, 31, 55, 23, 61, 29, 53, 21]
    ]

    private static func dither(_ tone: [Double], palette: [(UInt8, UInt8, UInt8)]) -> Bitmap {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let value = min(1, max(0, tone[y * width + x]))
                let threshold = (Double(bayer8[y % 8][x % 8]) + 0.5) / 64.0
                let level = value * 4
                let base = Int(level)
                let frac = level - Double(base)
                let index = min(4, base + (frac > threshold ? 1 : 0))
                let color = palette[index]
                let offset = (y * width + x) * 4
                pixels[offset] = color.0
                pixels[offset + 1] = color.1
                pixels[offset + 2] = color.2
                pixels[offset + 3] = 255
            }
        }
        return Bitmap(width: width, height: height, pixels: pixels)
    }

    private static func set(_ tone: inout [Double], x: Int, y: Int, _ value: Double) {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return }
        tone[y * width + x] = value
    }

    private static func paintSky(_ tone: inout [Double]) {
        for y in 0..<50 {
            let t = 0.10 + Double(y) / 80
            for x in 0..<width { tone[y * width + x] = t }
        }
        // Sparse stars, deterministic.
        for star in [(12, 8), (28, 14), (47, 6), (91, 11), (133, 9), (148, 16)] {
            set(&tone, x: star.0, y: star.1, 0.92)
        }
    }

    private static func paintSea(_ tone: inout [Double], state: State, frame: Int) {
        let tide = state.memoryPressure ?? 0.35
        let seaTop = 62 - Int((tide * 12).rounded())
        for y in seaTop..<height {
            for x in 0..<width {
                let wave = ((x / 3) + (frame / 2) + y) % 4
                let crest = wave == 0 ? 0.55 : 0.32
                tone[y * width + x] = crest + Double(y - seaTop) / 90
            }
        }
    }

    private static func paintIsland(_ tone: inout [Double]) {
        for y in 38..<74 {
            for x in 22..<140 {
                let nx = Double(x - 82) / 56
                let peak = 40.0 + abs(Double(x - 78)) * 0.28
                if Double(y) >= peak && nx * nx < 1.05 {
                    let shade = 0.38 + Double(y - 40) / 80
                    tone[y * width + x] = shade
                }
            }
        }
        // Beach lip
        for x in 30..<136 {
            set(&tone, x: x, y: 68, 0.62)
        }
    }

    private static func paintCrater(_ tone: inout [Double], state: State, frame: Int) {
        let heat = min(1, max(0, ((state.cpuCelsius ?? 42) - 40) / 55))
        for y in 34..<52 {
            for x in 70..<90 {
                let dx = abs(x - 80)
                if y >= 36 + dx / 2 && dx < 8 {
                    set(&tone, x: x, y: y, 0.25)
                }
            }
        }
        let flowHeight = 8 + Int(heat * 16)
        for i in 0..<flowHeight {
            let y = 44 + i
            let wobble = ((frame + i) % 3) - 1
            set(&tone, x: 79 + wobble, y: y, 0.72 + heat * 0.25)
            set(&tone, x: 80 + wobble, y: y, 0.95)
            set(&tone, x: 81 + wobble, y: y, 0.78 + heat * 0.2)
        }
        set(&tone, x: 80, y: 42, 1.0)
        set(&tone, x: 79, y: 43, 0.88)
        set(&tone, x: 81, y: 43, 0.88)
    }

    private static func paintMill(_ tone: inout [Double], state: State, frame: Int) {
        let rpm = state.fanRPM ?? 0
        let maxRPM = max(state.fanMaximumRPM ?? 1, 1)
        let speed = min(1, rpm / maxRPM)
        let cx = 46
        let cy = 44
        for y in 45..<66 {
            set(&tone, x: cx, y: y, 0.78)
            set(&tone, x: cx + 1, y: y, 0.62)
        }
        set(&tone, x: cx, y: cy, 0.95)
        let step = max(1, 6 - Int(speed * 5))
        let phase = (frame / step) % 8
        let dirs = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
        for arm in 0..<4 {
            let dir = dirs[(phase + arm * 2) % 8]
            for dist in 1...9 {
                set(&tone, x: cx + dir.0 * dist, y: cy + dir.1 * dist, 0.9)
            }
        }
    }

    private static func paintHouses(_ tone: inout [Double], state: State) {
        let ports = min(6, max(0, state.listeningPortCount ?? 0))
        let houses = [(100, 56), (112, 54), (124, 57)]
        for (index, origin) in houses.enumerated() {
            for y in origin.1..<(origin.1 + 9) {
                for x in origin.0..<(origin.0 + 10) {
                    set(&tone, x: x, y: y, 0.48)
                }
            }
            for x in origin.0..<(origin.0 + 10) {
                set(&tone, x: x, y: origin.1 - 1, 0.7)
                set(&tone, x: x, y: origin.1 - 2, x == origin.0 + 4 || x == origin.0 + 5 ? 0.7 : 0.55)
            }
            let lit = index < ports
            set(&tone, x: origin.0 + 3, y: origin.1 + 3, lit ? 0.98 : 0.22)
            set(&tone, x: origin.0 + 4, y: origin.1 + 3, lit ? 0.98 : 0.22)
            set(&tone, x: origin.0 + 3, y: origin.1 + 4, lit ? 0.98 : 0.22)
            set(&tone, x: origin.0 + 4, y: origin.1 + 4, lit ? 0.98 : 0.22)
        }
    }

    private static func paintSmoke(_ tone: inout [Double], frame: Int) {
        for i in 0..<12 {
            let x = 80 + ((frame + i * 2) % 7) - 3
            let y = 32 - i
            set(&tone, x: x, y: y, 0.82)
            set(&tone, x: x + 1, y: y, 0.7)
        }
    }

    private static func paintSalamander(_ tone: inout [Double], state: State, frame: Int) {
        let bob = (state.salamanderMood > 0 && (frame / 3) % 2 == 1) ? 1 : 0
        let x0 = 64
        let y0 = 63 - bob
        let pixels: [(Int, Int, Double)] = [
            (0, 1, 0.95), (1, 1, 0.95), (2, 1, 0.95), (3, 1, 0.95), (4, 1, 0.95),
            (5, 0, 0.95), (6, 1, 0.95),
            (1, 2, 0.8), (3, 2, 0.8),
            (6, 0, 1.0)
        ]
        for pixel in pixels {
            set(&tone, x: x0 + pixel.0, y: y0 + pixel.1, pixel.2)
        }
    }
}
