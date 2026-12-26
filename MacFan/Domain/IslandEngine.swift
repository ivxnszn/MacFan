import Foundation

/// Deterministic pixel island. One scene pixel is two points. The engine has
/// no clock and no randomness: the caller supplies the state and the motion.
///
/// Everything in the scene is a reading. Lava rises with the CPU temperature,
/// the mill turns with the fans, the tide is memory in use, each lit window is
/// a listening port, and smoke appears only when macOS reports thermal pressure.
enum IslandEngine {
    static let width = 194
    static let height = 118
    static let pixelScale = 2
    static let windowCount = 6

    struct State: Equatable, Sendable {
        var cpuCelsius: Double?
        var fanRPM: Double?
        var fanMaximumRPM: Double?
        /// Share of memory in use, from 0 to 1.
        var memoryPressure: Double?
        var listeningPortCount: Int?
        var thermalPressure: Bool
        var hasFan: Bool
        var mood: PixelMood

        /// Without a mood the ramp follows the temperature directly.
        init(
            cpuCelsius: Double?, fanRPM: Double?, fanMaximumRPM: Double?,
            memoryPressure: Double?, listeningPortCount: Int?,
            thermalPressure: Bool, hasFan: Bool, mood: PixelMood? = nil
        ) {
            self.cpuCelsius = cpuCelsius
            self.fanRPM = fanRPM
            self.fanMaximumRPM = fanMaximumRPM
            self.memoryPressure = memoryPressure
            self.listeningPortCount = listeningPortCount
            self.thermalPressure = thermalPressure
            self.hasFan = hasFan
            self.mood = mood ?? .current(cpuCelsius: cpuCelsius, thermalPressure: thermalPressure)
        }

        static let previewCool = State(
            cpuCelsius: 46, fanRPM: 0, fanMaximumRPM: 6_800,
            memoryPressure: 0.28, listeningPortCount: 2, thermalPressure: false, hasFan: true
        )
        static let previewWarm = State(
            cpuCelsius: 76, fanRPM: 2_600, fanMaximumRPM: 6_800,
            memoryPressure: 0.58, listeningPortCount: 3, thermalPressure: false, hasFan: true
        )
        static let previewHot = State(
            cpuCelsius: 91, fanRPM: 5_200, fanMaximumRPM: 6_800,
            memoryPressure: 0.74, listeningPortCount: 4, thermalPressure: false, hasFan: true
        )
        static let previewThrottled = State(
            cpuCelsius: 103, fanRPM: 6_800, fanMaximumRPM: 6_800,
            memoryPressure: 0.92, listeningPortCount: 6, thermalPressure: true, hasFan: true
        )
        static let previewMute = State(
            cpuCelsius: nil, fanRPM: nil, fanMaximumRPM: nil,
            memoryPressure: nil, listeningPortCount: nil, thermalPressure: false, hasFan: true
        )

        /// 0 at rest, 1 where macOS normally has to step in.
        var heat: Double {
            guard mood != .silent, let cpuCelsius else { return 0 }
            return min(1, max(0, (cpuCelsius - 45) / 58))
        }

        /// How far the mill turns in one frame, in radians.
        var millStep: Double {
            guard hasFan, let fanRPM, let fanMaximumRPM, fanMaximumRPM > 0, fanRPM.isFinite else { return 0 }
            return min(1, max(0, fanRPM / fanMaximumRPM)) * 0.62
        }

        var litWindows: Int { min(IslandEngine.windowCount, max(0, listeningPortCount ?? 0)) }
    }

    /// What moves. The view advances it; a still picture uses the default.
    struct Motion: Equatable, Sendable {
        var frame = 96
        var millAngle = 0.35
        /// Frames since the salamander was greeted.
        var sinceGreeting: Int?
        /// The salamander's glasses and the shooting star are decoration. They
        /// never touch the lava, the smoke, or any other reading.
        var celebrating = false

        mutating func advance(_ state: State) {
            frame += 1
            millAngle = (millAngle + state.millStep).truncatingRemainder(dividingBy: .pi * 2)
            if let greeted = sinceGreeting { sinceGreeting = greeted < 24 ? greeted + 1 : nil }
        }
    }

    struct Bitmap: Equatable, Sendable {
        var width: Int
        var height: Int
        /// RGBA, one byte per channel.
        var pixels: [UInt8]
    }

    static func salamanderFrame(width: Int) -> (x: Range<Int>, y: Range<Int>) {
        let left = max(140, width) / 10
        return ((left - 4)..<(left + 26), (height - 30)..<height)
    }

    static func render(_ state: State, motion: Motion = Motion(), width: Int = width) -> Bitmap {
        var renderer = IslandRenderer()
        return renderer.render(state, motion: motion, width: width)
    }
}

/// Draws the scene. The land and the sky change only with the temperature, so
/// they are kept between frames and an animation tick repaints what moves.
struct IslandRenderer: Sendable {
    private struct BackdropKey: Equatable, Sendable {
        let width: Int
        let heatStep: Int
    }

    private static let horizon = 88
    private static let craterY = 42

    private var backdropKey: BackdropKey?
    private var backdrop: [Float] = []
    /// True where land hides the sky, so stars and smoke stay behind it.
    private var land: [Bool] = []
    private var ripples: [Ripple] = []

    mutating func render(_ state: IslandEngine.State, motion: IslandEngine.Motion, width: Int) -> IslandEngine.Bitmap {
        let width = max(140, width)
        let key = BackdropKey(width: width, heatStep: Int((state.heat * 40).rounded()))
        if key != backdropKey {
            var canvas = PixelCanvas(width: width, height: IslandEngine.height)
            Self.paintSky(&canvas, heat: Double(key.heatStep) / 40)
            canvas.beginMask()
            Self.paintHills(&canvas)
            Self.paintVolcano(&canvas, heat: Double(key.heatStep) / 40)
            Self.paintShore(&canvas)
            backdrop = canvas.tone
            land = canvas.mask
            backdropKey = key
        }
        if ripples.count != width { ripples = Ripple.columns(width) }

        var canvas = PixelCanvas(width: width, height: IslandEngine.height, tone: backdrop, mask: land)
        Self.paintStars(&canvas, motion: motion)
        if state.thermalPressure { Self.paintSmoke(&canvas, frame: motion.frame) }
        Self.paintCrater(&canvas, heat: state.heat, frame: motion.frame)
        Self.paintLava(&canvas, heat: state.heat, frame: motion.frame)
        if state.thermalPressure { Self.paintEruption(&canvas, frame: motion.frame) }
        Self.paintHouses(&canvas, lit: state.litWindows)
        if state.hasFan { Self.paintMill(&canvas, angle: motion.millAngle) }
        Self.paintSea(&canvas, ripples: ripples, state: state, frame: motion.frame)
        Self.paintSalamander(&canvas, motion: motion)
        return canvas.bitmap(ramp: state.mood.ramp)
    }

    // MARK: - Backdrop

    private static func paintSky(_ canvas: inout PixelCanvas, heat: Double) {
        let centre = Double(canvas.width / 2)
        let textEdge = Double(canvas.width) * 0.6
        for y in 0..<canvas.height {
            for x in 0..<canvas.width {
                guard y < horizon else { continue }
                let distance = hypot((Double(x) - centre) / 1.3, Double(y - craterY))
                var tone = 0.03 + 0.44 * pow(Double(y) / Double(horizon), 2.1)
                    + heat * 0.42 * exp(-distance * distance / 700)
                // The headline sits here, so the sky stays calm behind it.
                if y < 50, Double(x) < textEdge {
                    tone *= 1 - 0.85 * min(1, (textEdge - Double(x)) / 26) * min(1, Double(50 - y) / 14)
                }
                canvas.put(x, y, tone)
            }
        }
    }

    private static func paintHills(_ canvas: inout PixelCanvas) {
        for x in 0..<canvas.width {
            let height = 6 + 5 * sin(Double(x) * 0.05 + 1) + 3 * sin(Double(x) * 0.13)
            for y in stride(from: Int(Double(horizon) - height), to: horizon, by: 1) { canvas.put(x, y, 0.3) }
        }
    }

    private static func paintVolcano(_ canvas: inout PixelCanvas, heat: Double) {
        let centre = canvas.width / 2
        for y in craterY..<(horizon + 4) {
            let depth = Double(y - craterY)
            let halfWidth = 6 + depth * 0.72 + depth * depth * 0.0135
            let ragged = (noise(y >> 1, 5) * 2).rounded()
            for x in Int(-halfWidth - ragged)...Int(halfWidth) {
                let across = Double(x) / halfWidth
                let ridge = sin(Double(x) * 0.42 + depth * 0.16) * 0.07 + (noise((centre + x) >> 1, y >> 1) - 0.5) * 0.1
                let lit = across > 0.05 + 0.1 * sin(depth * 0.26) + 0.05 * sin(depth * 0.9)
                canvas.put(centre + x, y, (lit ? 0.62 - 0.3 * across : 0.2 + 0.06 * across) + ridge + heat * 0.12 * (1 - depth / 50))
            }
        }
    }

    private static func paintShore(_ canvas: inout PixelCanvas) {
        let left = canvas.width / 10, right = canvas.width * 93 / 100
        for x in left..<right {
            let edge = Double(min(x - left, right - x))
            let height = min(8, edge * 0.35) + sin(Double(x) * 0.2)
            for y in stride(from: Int(Double(horizon + 1) - height), to: horizon + 9, by: 1) {
                canvas.put(x, y, Double(y) < Double(horizon + 3) - height ? 0.34 : 0.14 + (noise(x, y) > 0.86 ? 0.12 : 0))
            }
        }
        let palm: [Character: Double] = ["#": 0.1, "o": 0.45]
        for (share, rise) in [(0.15, 16), (0.68, 15), (0.88, 14)] {
            canvas.sprite(IslandSprites.palm, x: Int(Double(canvas.width) * share), y: horizon - rise, tones: palm)
        }
    }

    // MARK: - What moves

    private static func paintStars(_ canvas: inout PixelCanvas, motion: IslandEngine.Motion) {
        let width = Double(canvas.width)
        for index in 0..<(46 * canvas.width / IslandEngine.width) {
            let x = Int(noise(index, 3) * width), y = Int(noise(index, 7) * 58)
            // The headline and the temperature own the upper corners.
            if (Double(x) < width * 0.56 && y < 40) || (Double(x) > width * 0.6 && y < 44) { continue }
            let awake = noise(index, motion.frame >> 3) > 0.12
            canvas.putBehindLand(x, y, awake ? (noise(index, 9) > 0.6 ? 0.95 : 0.55) : 0.3)
        }
        guard motion.celebrating else { return }
        let step = motion.frame % 48
        guard step < 16 else { return }
        for tail in 0..<7 {
            canvas.putBehindLand(Int(width * 0.86) - step * 4 + tail * 2, 44 + step - tail / 2, 1 - Double(tail) * 0.13)
        }
    }

    /// The wind carries it towards the mill, clear of the sentences.
    private static func paintSmoke(_ canvas: inout PixelCanvas, frame: Int) {
        let centre = Double(canvas.width / 2), time = Double(frame) / 8
        for index in 0..<9 {
            let age = (time * 0.5 + Double(index) / 9).truncatingRemainder(dividingBy: 1)
            let radius = 2 + age * 6
            let x = centre + 6 + age * 58 + sin(Double(index) * 2.1 + time) * 2
            let y = Double(craterY) - 2 - age * 20
            let reach = Int(radius)
            for dy in -reach...reach {
                for dx in -reach...reach where Double(dx * dx + dy * dy) < radius * radius {
                    canvas.putBehindLand(Int(x) + dx, Int(y) + dy, 0.62 - age * 0.42 + Double(dx - dy) / radius * 0.08)
                }
            }
        }
    }

    private static func paintCrater(_ canvas: inout PixelCanvas, heat: Double, frame: Int) {
        let centre = canvas.width / 2, time = Double(frame) / 8
        for x in -6...6 {
            canvas.put(centre + x, craterY - 1, heat > 0.3 ? 0.92 : 0.08)
            canvas.put(centre + x, craterY, heat > 0.06 ? 0.8 + 0.2 * sin(time * 4 + Double(x)) : 0.2)
        }
    }

    private static func paintLava(_ canvas: inout PixelCanvas, heat: Double, frame: Int) {
        let centre = Double(canvas.width / 2), time = Double(frame) / 8
        let streams: [(slope: Double, weight: Double)] = [(0.9, 1), (-1.1, 0.8), (0.25, 0.62)]
        for (index, stream) in streams.enumerated() {
            let length = Int(heat * 62 * stream.weight) - index * 7
            guard length > 0 else { continue }
            var x = centre + Double(index - 1) * 3
            for step in 0..<min(length, horizon + 2 - craterY) {
                let y = craterY + step
                x += stream.slope * 0.38 + sin(Double(step) * 0.5 + Double(index * 2)) * 0.5
                let column = Int(x), tone = 0.86 + 0.14 * sin(Double(step) * 0.8 - time * 6)
                canvas.put(column, y, tone)
                canvas.put(column + 1, y, tone)
                if Double(step) > Double(length) * 0.4 { canvas.put(column + 2, y, 0.7) }
                canvas.add(column - 1, y, 0.18)
                canvas.add(column + 3, y, 0.18)
            }
        }
    }

    private static func paintEruption(_ canvas: inout PixelCanvas, frame: Int) {
        let centre = Double(canvas.width / 2), time = Double(frame) / 8
        for index in 0..<12 {
            let age = (time * 1.3 + noise(index, 1)).truncatingRemainder(dividingBy: 1)
            let speed = (noise(index, 2) - 0.5) * 42
            canvas.put(Int(centre + speed * age), Int(Double(craterY) - 26 * age * (1 - age) * (1 + noise(index, 4)) - 1), 1)
        }
    }

    private static func paintHouses(_ canvas: inout PixelCanvas, lit: Int) {
        var window = 0
        for (share, width) in [(0.24, 13), (0.325, 11), (0.4, 9)] {
            let x = Int(Double(canvas.width) * share), y = horizon - 13
            for row in 0..<5 {
                for column in (3 - row)..<(width + row - 3) { canvas.put(x + column, y - 4 + row, 0.06) }
            }
            for row in 0..<11 {
                for column in 0..<width { canvas.put(x + column, y + 1 + row, column > width - 3 ? 0.55 : 0.36) }
            }
            for pane in 0..<2 {
                for column in 0..<2 {
                    for row in 0..<3 { canvas.put(x + 2 + pane * 4 + column, y + 4 + row, window < lit ? 1 : 0.05) }
                }
                window += 1
            }
        }
    }

    private static func paintMill(_ canvas: inout PixelCanvas, angle: Double) {
        let centreX = canvas.width * 79 / 100, centreY = horizon - 24
        for y in (centreY - 3)..<horizon {
            let halfWidth = 2.5 + Double(y - centreY) * 0.13
            for x in Int(-halfWidth)...Int(halfWidth) { canvas.put(centreX + x, y, x > 0 ? 0.62 : 0.3) }
        }
        for x in -3...3 {
            for y in 0..<(4 - abs(x)) { canvas.put(centreX + x, centreY - 4 - y, 0.08) }
        }
        for arm in 0..<4 {
            let turn = angle + Double(arm) * .pi / 2
            let cosine = cos(turn), sine = sin(turn)
            for reach in 2..<15 {
                for across in 0..<(reach > 4 ? 4 : 1) {
                    let x = Double(centreX) + cosine * Double(reach) - sine * Double(across)
                    let y = Double(centreY) + sine * Double(reach) + cosine * Double(across)
                    let isFrame = across == 0 || across == 3 || reach == 14
                    canvas.put(Int(x.rounded()), Int(y.rounded()), isFrame ? 1 : 0.74)
                }
            }
        }
        canvas.put(centreX, centreY, 0.05)
    }

    /// Every pixel of the water, eight times a second: the largest cost of a
    /// frame. Each wave is sin(column + row), so the sines of the columns are
    /// kept and a pixel needs no trigonometry.
    private static func paintSea(_ canvas: inout PixelCanvas, ripples: [Ripple], state: IslandEngine.State, frame: Int) {
        let centre = Double(canvas.width / 2), time = Double(frame) / 8
        let memory = min(1, max(0, state.memoryPressure ?? 0.35))
        let surface = horizon + 3 - Int((memory * 9).rounded())
        for y in surface..<canvas.height {
            let depth = Double(y - surface) / Double(canvas.height - surface)
            let short = Double(y) * 1.7 + time * 1.5, long = -Double(y) * 0.9 - time
            let row = Ripple(shortSine: sin(short), shortCosine: cos(short), longSine: sin(long), longCosine: cos(long))
            let reach = 9 + depth * 16
            for x in 0..<canvas.width {
                let wave = ripples[x].height(over: row)
                var tone = (0.3 - 0.3 * depth) + (wave > 1.25 ? 0.26 * (1 - depth) : 0)
                let spread = (Double(x) - centre) / reach
                // Further out the glow is too faint for five tones.
                if state.heat > 0, abs(spread) < 3 {
                    tone += exp(-spread * spread) * state.heat * 0.6 * (wave > 0 ? 1 : 0.35) * (1 - depth)
                }
                canvas.put(x, y, y == surface ? 0.72 : max(0, tone))
            }
        }
    }

    /// The two waves of the sea at one column, or at one row and moment.
    private struct Ripple: Sendable {
        var shortSine: Double, shortCosine: Double
        var longSine: Double, longCosine: Double

        /// sin(a + b) = sin a · cos b + cos a · sin b, for both waves.
        func height(over row: Ripple) -> Double {
            shortSine * row.shortCosine + shortCosine * row.shortSine
                + longSine * row.longCosine + longCosine * row.longSine
        }

        static func columns(_ width: Int) -> [Ripple] {
            (0..<width).map { x in
                let short = Double(x) * 0.16, long = Double(x) * 0.05
                return Ripple(shortSine: sin(short), shortCosine: cos(short), longSine: sin(long), longCosine: cos(long))
            }
        }
    }

    private static func paintSalamander(_ canvas: inout PixelCanvas, motion: IslandEngine.Motion) {
        let hops = [0, 3, 5, 6, 5, 3, 1, 0]
        let greeted = motion.sinceGreeting
        let hop = greeted.map { $0 < hops.count ? hops[$0] : 0 } ?? 0
        let x = canvas.width / 10, y = canvas.height - 22 - hop
        for column in -4..<26 {
            for row in 0..<6 where Double(row) > Double(abs(column - 11)) * 0.2 - 1 {
                canvas.put(x + column, canvas.height - 14 + row, row == 0 ? 0.5 : row == 1 ? 0.3 : 0.1)
            }
        }
        let blinking = motion.frame % 40 < 2
        canvas.sprite(IslandSprites.salamander, x: x, y: y, tones: ["#": 0.02, "o": 0.78, "*": blinking ? 0.78 : 1])
        if motion.celebrating {
            for column in 13..<20 { canvas.put(x + column, y + 2, 0.02) }
            for column in [14, 15, 17, 18] { canvas.put(x + column, y + 3, 0.02) }
        }
        if let greeted, greeted < 16 {
            for (index, spark) in [(24, -2), (27, -6), (23, -9)].enumerated() where greeted > index * 2 {
                canvas.put(x + spark.0, y + spark.1, 1)
                canvas.put(x + spark.0 + 1, y + spark.1, 1)
            }
        }
    }

    /// A fixed hash, so the same column always has the same rock.
    private static func noise(_ a: Int, _ b: Int) -> Double {
        var hash = Int32(truncatingIfNeeded: a) &* 374_761_393 &+ Int32(truncatingIfNeeded: b) &* 668_265_263
        hash = (hash ^ Int32(bitPattern: UInt32(bitPattern: hash) >> 13)) &* 1_274_126_177
        let mixed = UInt32(bitPattern: hash) ^ (UInt32(bitPattern: hash) >> 16)
        return Double(mixed) / 4_294_967_296
    }
}

/// A tone buffer with bounds-checked writes.
private struct PixelCanvas {
    let width: Int
    let height: Int
    private(set) var tone: [Float]
    private(set) var mask: [Bool]
    private var recordsMask = false

    init(width: Int, height: Int, tone: [Float]? = nil, mask: [Bool]? = nil) {
        self.width = width
        self.height = height
        self.tone = tone ?? [Float](repeating: 0, count: width * height)
        self.mask = mask ?? [Bool](repeating: false, count: width * height)
    }

    mutating func beginMask() { recordsMask = true }

    mutating func put(_ x: Int, _ y: Int, _ value: Double) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        tone[y * width + x] = Float(value)
        if recordsMask { mask[y * width + x] = true }
    }

    mutating func putBehindLand(_ x: Int, _ y: Int, _ value: Double) {
        guard x >= 0, y >= 0, x < width, y < height, !mask[y * width + x] else { return }
        tone[y * width + x] = Float(value)
    }

    mutating func add(_ x: Int, _ y: Int, _ value: Double) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        tone[y * width + x] = min(1, tone[y * width + x] + Float(value))
    }

    mutating func sprite(_ rows: [String], x: Int, y: Int, tones: [Character: Double]) {
        for (row, line) in rows.enumerated() {
            for (column, character) in line.enumerated() {
                if let value = tones[character] { put(x + column, y + row, value) }
            }
        }
    }

    func bitmap(ramp: [UInt32]) -> IslandEngine.Bitmap {
        let colors = ramp.map(PixelMood.components)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                let color = colors[PixelDither.level(tone[index], x: x, y: y)]
                pixels[index * 4] = color.red
                pixels[index * 4 + 1] = color.green
                pixels[index * 4 + 2] = color.blue
            }
        }
        return IslandEngine.Bitmap(width: width, height: height, pixels: pixels)
    }
}
