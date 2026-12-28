import Foundation

/// The landscape of the Horizon style. Everything in it is a reading:
/// the sun is as high as the CPU is hot, the near ridge is the temperature over
/// the kept trail, the far ridge is the speed of the fans over the same time,
/// the wind blows as fast as they turn now, and the salamander runs when the
/// processor works. Without a temperature there is no sun and no ridge.
struct HorizonScene: PixelScene {
    struct State: Equatable, Sendable {
        var mood: PixelMood
        var celsius: Double?
        /// Temperatures from the oldest to the newest. Nil where none was kept.
        var ridge: [Double?] = []
        /// Fan speed over the same time, from 0 to 1.
        var farRidge: [Double?] = []
        /// Fan speed now, from 0 to 1.
        var wind = 0.0
        /// The processor is working, so the salamander runs.
        var isBusy = false
        /// Columns from the left that hold the figures. No wind crosses them.
        var textColumns = 82
        /// Rows from the top that hold the figures. No ridge reaches them, nor
        /// the salamander that walks on it.
        var textRows = 0
        /// Rows of the tabs, at the very top. No wind crosses them.
        var topRows = 0
        /// Columns before the ridge begins, for a strip that has the figures
        /// beside the land and not above it.
        var leading = 0
        /// Sunglasses and a shooting star. They never touch a reading.
        var celebrates = false
    }

    static let coldest = 35.0
    static let hottest = 105.0
    /// Where a temperature stands between the two, from 0 to 1. Every picture of
    /// MacFan uses this one scale, and it is linear: ten degrees are ten degrees.
    static func share(of celsius: Double) -> Double {
        guard celsius.isFinite else { return 0 }
        return min(1, max(0, (celsius - coldest) / (hottest - coldest)))
    }

    /// From the centre of the sun to the right edge. It never meets the figures.
    static let sunInset = 22
    private static let fadeFrames = 9
    private static let riseFrames = 9

    private struct Backdrop {
        let key: BackdropKey
        let picture: PixelBitmap
        /// First row of the near ridge, by column.
        let ridge: [Int]
    }

    /// The ground where nothing was recorded: still water, five rows of it.
    private static let water = 5

    private struct BackdropKey: Equatable {
        let mood: PixelMood
        let sunRow: Int?
        let sunRadius: Int
        let rise: Int
        let width: Int
        let height: Int
        let textRows: Int
        let leading: Int
        let ridge: [Double?]
        let farRidge: [Double?]
    }

    private(set) var state: State
    private var frame = 0
    /// The temperature on its way to the current one, so the sun travels.
    private var shownCelsius = coldest
    private var rise = 0
    private var fadesFrom: PixelMood?
    private var fade = fadeFrames
    private var hop: Int?
    private var walked = 0.0
    private var backdrop: Backdrop?
    private var previous: Backdrop?

    init(_ state: State) { self.state = state }

    mutating func show(_ next: State) {
        if next.mood != state.mood {
            fadesFrom = state.mood
            fade = 0
            previous = nil
        }
        state = next
    }

    var isMoving: Bool {
        fade < Self.fadeFrames || rise < Self.riseFrames || abs(target - shownCelsius) > 0.25
            || streaks > 0 || state.isBusy || state.celebrates || hop != nil
    }

    mutating func advance() {
        frame += 1
        if fade < Self.fadeFrames { fade += 1 }
        if rise < Self.riseFrames { rise += 1 }
        let missing = target - shownCelsius
        shownCelsius = abs(missing) <= 0.5 ? target : shownCelsius + (missing < 0 ? -1 : 1) * max(0.5, abs(missing) * 0.3)
        if state.isBusy { walked += 1 }
        if let step = hop { hop = step < Self.hops.count - 1 ? step + 1 : nil }
    }

    mutating func settle() {
        fade = Self.fadeFrames
        rise = Self.riseFrames
        shownCelsius = target
        hop = nil
    }

    private var target: Double {
        min(Self.hottest, max(Self.coldest, state.celsius ?? Self.coldest))
    }

    private var streaks: Int {
        state.wind.isFinite ? Int((min(1, max(0, state.wind)) * 10).rounded(.up)) : 0
    }

    // MARK: - Drawing

    mutating func draw(width: Int, height: Int) -> PixelBitmap {
        let land = settled(mood: state.mood, width: width, height: height, kept: backdrop)
        backdrop = land
        var picture = land.picture
        if fade < Self.fadeFrames, let fadesFrom {
            let old = settled(mood: fadesFrom, width: width, height: height, kept: previous)
            previous = old
            let progress = Float(fade + 1) / Float(Self.fadeFrames + 1)
            for y in 0..<height {
                for x in 0..<width where PixelDither.thresholds[(y & 7) * 8 + (x & 7)] > progress {
                    picture.put(x, y, word: old.picture[x, y])
                }
            }
        }
        let palette = HorizonPalette.of(state.mood)
        drawWind(&picture, ridge: land.ridge, sun: palette.sun)
        if state.celebrates { drawShootingStar(&picture, sun: palette.sun) }
        drawSalamander(&picture, ridge: land.ridge, palette: palette)
        return picture
    }

    /// The land and the sky, painted again only when a reading moved them.
    private func settled(mood: PixelMood, width: Int, height: Int, kept: Backdrop?) -> Backdrop {
        let share = (shownCelsius - Self.coldest) / (Self.hottest - Self.coldest)
        let radius = Int((11 + share * 7).rounded()), risen = Int((Double(height) * (0.75 - share * 0.5)).rounded())
        let key = BackdropKey(
            mood: mood,
            // It climbs up to the buttons and no further. A strip is too low for it.
            sunRow: state.celsius == nil || (state.leading > 0 && height < 45) ? nil : max(state.topRows + radius, risen),
            sunRadius: radius,
            rise: rise, width: width, height: height, textRows: state.textRows, leading: min(state.leading, width / 2), ridge: state.ridge, farRidge: state.farRidge
        )
        if let kept, kept.key == key { return kept }
        return Self.paint(key)
    }

    private static func paint(_ key: BackdropKey) -> Backdrop {
        let width = key.width, height = key.height, rows = Double(height)
        let palette = HorizonPalette.of(key.mood)
        let sky = palette.sky.map(PixelBitmap.word), far = PixelBitmap.word(palette.far)
        let ground = PixelBitmap.word(palette.ground), sun = PixelBitmap.word(palette.sun)
        let grown = Double(key.rise) / Double(riseFrames)
        let foothills = 5, room = max(0, height - key.textRows - (key.textRows > 0 ? salamanderHeight : 0))
        // A strip has no figure in its sky, so its land may stand higher.
        let summit = key.leading > 0 ? rows * 0.58 : min(rows * 0.5, Double(max(0, room - foothills)))
        let farSummit = min(rows * 0.44, Double(max(0, room - 18)))
        let trail = [Double?](repeating: nil, count: key.leading) + TrailSeries.fit(key.ridge, to: width - key.leading)
        var near = trail.map { value -> Int in
            height - foothills - Int(((value.map(share) ?? 0) * summit * grown).rounded())
        }
        // Beside the figures the land goes on flat from the first reading. It has
        // no crest there, so nobody takes it for a temperature.
        if key.leading > 0, key.leading < width {
            // The first reading is rarely in the very first column.
            let first = trail.firstIndex { $0 != nil } ?? width, shore = first - key.leading <= 18 ? first : key.leading
            for x in 0..<shore { near[x] = near[min(shore, width - 1)] }
        }
        // The crest carries the colour of its own temperature, so an old peak
        // still looks hot under a cool sky. Where it would melt into the sky of
        // the same colour, it takes the light of the sun.
        let crest = trail.map { value -> UInt32 in
            guard let value else { return ground }
            let was = PixelMood.current(cpuCelsius: value, thermalPressure: false)
            return was == key.mood ? sun : PixelBitmap.word(HorizonPalette.of(was).sky[3])
        }
        let fans = [Double?](repeating: nil, count: key.leading) + TrailSeries.fit(key.farRidge, to: width - key.leading)
        let distant = fans.enumerated().map { x, value -> Int in
            let hill = 4 + 3 * sin(Double(x) * 0.19) + 2 * sin(Double(x) * 0.07 + 2)
            return height - min(room, 9 + Int((hill + (value ?? 0) * farSummit * grown).rounded()))
        }
        let sunX = Double(width - sunInset), radius = Double(key.sunRadius), halo = 9.0
        var picture = PixelBitmap(width: width, height: height, fill: palette.ground)
        for y in 0..<height {
            // The light gathers low, so the sky stays dark behind the figures.
            let light = min(3.999, pow(Double(y) / (rows - 14), 1.6) * 4)
            for x in 0..<width {
                // Beside a strip the figures stand in the sky itself, so it stays dark
                // there and gets lighter over some fifty columns.
                let tone = min(light, key.leading == 0 ? 4 : 1.2 + 2.8 * max(0, Double(x - key.leading + 6) / 48))
                let band = Int(tone), blend = Float(tone - Double(band))
                if trail[x] == nil, x >= key.leading, y >= height - water, (x + y) % 2 == 0 {
                    picture.put(x, y, word: far)
                    continue
                }
                if y > near[x] + 1 { continue }
                let threshold = PixelDither.thresholds[(y & 7) * 8 + (x & 7)]
                let color: UInt32
                if y >= near[x] {
                    color = crest[x]
                } else if y >= distant[x], distant[x] <= near[x] - 3 {
                    color = threshold < Float(y - distant[x]) / 40 ? ground : far
                } else {
                    var level = blend > threshold ? band + 1 : band
                    var isSun = false
                    if let row = key.sunRow {
                        let distance = hypot(Double(x) - sunX, Double(y - row))
                        isSun = distance < radius
                        if !isSun, distance < radius + halo, Double(threshold) > 0.35 + (distance - radius) / 13 { level = min(4, band + 1) }
                    }
                    color = isSun ? sun : sky[level]
                }
                picture.put(x, y, word: color)
            }
        }
        return Backdrop(key: key, picture: picture, ridge: near)
    }

    private func drawWind(_ picture: inout PixelBitmap, ridge: [Int], sun: UInt32) {
        let width = picture.width, height = Double(picture.height), ink = PixelBitmap.word(sun)
        for index in 0..<streaks {
            // Every other streak runs low, where it may cross the full width.
            let isLow = index % 2 == 1
            let high = Double(state.topRows) + (height * 0.46 - Double(state.topRows)) * (0.13 + Self.noise(index, 5) * 0.87)
            let y = Int(isLow ? height * (0.6 + Self.noise(index, 3) * 0.14) : high)
            let length = 7 + Int(Self.noise(index, 7) * 14), from = isLow ? 0 : min(state.textColumns, width)
            let span = Double(width - from + length)
            let travelled = Double(frame) * (2 + 3 * min(1, state.wind)) + Self.noise(index, 9) * span
            let start = from - length + Int(travelled.truncatingRemainder(dividingBy: span))
            for step in 0..<length {
                let x = start + step
                // The tail breaks up.
                guard x >= from, x < width, step > length / 3 || step % 2 == 1, y < ridge[x] - 1 else { continue }
                picture.put(x, y, word: ink)
            }
        }
    }

    private func drawShootingStar(_ picture: inout PixelBitmap, sun: UInt32) {
        let step = frame % 48
        guard step < 16 else { return }
        for tail in 0..<8 where tail < 3 || tail % 2 == 0 {
            picture.put(picture.width - 6 - step * 4 + tail * 2, state.topRows + 3 + step - tail / 2, word: PixelBitmap.word(sun))
        }
    }

    // MARK: - The salamander

    private static let hops = [0, 3, 5, 6, 6, 5, 3, 0]
    private static let length = 21
    private static let salamanderHeight = 9

    /// Its left edge. It crosses the ridge from left to right and comes back.
    private func salamanderColumn(width: Int) -> Int {
        let span = Double(width + Self.length)
        let start = Double(width) * 0.42 + Double(Self.length)
        return Int((start + walked).truncatingRemainder(dividingBy: span)) - Self.length
    }

    /// Where it stands, in pixels, with some room around it.
    var salamanderFrame: (x: Range<Int>, y: Range<Int>)? {
        guard let ridge = backdrop?.ridge, !ridge.isEmpty else { return nil }
        let x = salamanderColumn(width: ridge.count), foot = foot(at: x, ridge: ridge)
        return ((x - 2)..<(x + Self.length + 2), (foot - 14)..<(foot + 4))
    }

    /// It hops when it is clicked.
    mutating func touch(x: Int, y: Int) -> Bool {
        guard let home = salamanderFrame, home.x.contains(x), home.y.contains(y) else { return false }
        hop = 0
        return true
    }

    private func foot(at x: Int, ridge: [Int]) -> Int {
        let feet = [x + 5, x + 14].filter(ridge.indices.contains)
        return feet.map { ridge[$0] }.min() ?? ridge.last ?? 0
    }

    private func drawSalamander(_ picture: inout PixelBitmap, ridge: [Int], palette: HorizonPalette) {
        guard !ridge.isEmpty else { return }
        let x = salamanderColumn(width: picture.width)
        let y = foot(at: x, ridge: ridge) - 8 - (hop.map { Self.hops[$0] } ?? 0)
        let rows = state.isBusy && frame % 4 > 1 ? PixelSprites.salamanderStride : PixelSprites.salamander
        picture.sprite(rows, x: x, y: y, inks: ["#": palette.ground, "o": palette.sun, "*": palette.sky[3]])
        if state.celebrates {
            for column in 13..<20 { picture.put(x + column, y + 2, word: PixelBitmap.word(palette.ground)) }
            for column in [14, 15, 17, 18] { picture.put(x + column, y + 3, word: PixelBitmap.word(palette.ground)) }
        }
    }

    /// A fixed hash, so the same streak always takes the same path.
    private static func noise(_ a: Int, _ b: Int) -> Double {
        var hash = Int32(truncatingIfNeeded: a) &* 374_761_393 &+ Int32(truncatingIfNeeded: b) &* 668_265_263
        hash = (hash ^ Int32(bitPattern: UInt32(bitPattern: hash) >> 13)) &* 1_274_126_177
        let mixed = UInt32(bitPattern: hash) ^ (UInt32(bitPattern: hash) >> 16)
        return Double(mixed) / 4_294_967_296
    }
}
