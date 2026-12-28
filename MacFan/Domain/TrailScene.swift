import Foundation

/// The kept trail in the hand of the three styles without a landscape: dots on
/// paper, a liquid-crystal screen, or one filled line. The height is the
/// temperature on one linear scale; the thin mark is the speed of the fans.
/// It grows once, then it is a still picture that costs nothing.
struct TrailScene: PixelScene {
    struct State: Equatable, Sendable {
        var style: AppStyle
        var mood: PixelMood
        /// From the oldest to the newest. Nil where none was kept.
        var ridge: [Double?] = []
        /// Fan speed over the same time, from 0 to 1.
        var farRidge: [Double?] = []
        /// The figures stand in this corner, in pixels. Nothing is drawn there.
        var textColumns = 0
        var textRows = 0
        /// Rows of the tabs. The trail never reaches them.
        var topRows = 0
        /// Pixels before the trail begins, for a strip that has the figures
        /// beside the trail and not above it.
        var leading = 0
    }

    /// Pixels from one mark to the next.
    static func pitch(_ style: AppStyle) -> Int {
        switch style {
        case .paper: 4
        case .pocket: 3
        case .horizon, .lines: 2
        }
    }

    private static let growth = 8
    private(set) var state: State
    private var grown = 0

    init(_ state: State) { self.state = state }

    mutating func show(_ next: State) { state = next }
    var isMoving: Bool { grown < Self.growth }
    mutating func advance() { grown = min(Self.growth, grown + 1) }
    mutating func settle() { grown = Self.growth }

    func draw(width: Int, height: Int) -> PixelBitmap {
        let palette = state.style.palette(state.mood), heat = HeatInk.of(state.style, mood: state.mood)
        var picture = PixelBitmap(width: width, height: height, fill: palette.ground)
        guard width > 0, height > 0 else { return picture }
        // It overshoots by nothing: the last step is the reading.
        let progress = 1 - pow(1 - Double(grown) / Double(Self.growth), 2)
        let pitch = Self.pitch(state.style), columns = (width + pitch - 1) / pitch
        let rows = max(1, (height - state.topRows) / pitch)
        let first = min(columns / 2, (state.leading + pitch - 1) / pitch), empty = [Double?](repeating: nil, count: first)
        let ridge = empty + TrailSeries.fit(state.ridge, to: columns - first), fans = empty + TrailSeries.fit(state.farRidge, to: columns - first)
        for column in first..<columns {
            let x = column * pitch
            let isBehindFigures = x < state.textColumns
            let room = isBehindFigures ? max(0, (height - state.textRows) / pitch) : rows
            let celsius = ridge[column]
            let filled = celsius.map { max(1, Int((HorizonScene.share(of: $0) * Double(rows) * progress).rounded())) } ?? 0
            let fanRow = fans[column].map { min(rows - 1, Int((min(1, max(0, $0)) * Double(rows - 1) * progress).rounded())) }
            switch state.style {
            case .lines, .horizon:
                line(&picture, x: x, filled: min(filled, room), fanRow: fanRow, celsius: celsius, palette: palette, heat: heat)
            case .paper, .pocket:
                for row in 0..<room {
                    let y = height - (row + 1) * pitch
                    let isFan = fanRow == row
                    let ink: UInt32
                    if row < filled {
                        ink = isFan ? palette.ground : dotInk(celsius, row: row, column: column, palette: palette, heat: heat)
                    } else if celsius == nil {
                        // Nobody was there to measure: every other mark is missing.
                        if (row + column) % 2 == 0 { continue }
                        ink = heat.empty
                    } else {
                        ink = isFan ? StylePalette.mix(palette.label, into: palette.ground, 0.8) : heat.empty
                    }
                    mark(&picture, x: x, y: y, size: pitch - 1, word: PixelBitmap.word(ink))
                }
            }
        }
        return picture
    }

    private func dotInk(_ celsius: Double?, row: Int, column: Int, palette: StylePalette, heat: HeatInk) -> UInt32 {
        let isHot = (celsius ?? 0) >= 82
        if state.style == .paper { return isHot ? heat.color(celsius) : palette.ink }
        // One ink only, so heat is a matter of density.
        return isHot || (row + column) % 2 == 0 ? palette.ink : StylePalette.mix(palette.ink, into: palette.ground, 0.5)
    }

    private func line(
        _ picture: inout PixelBitmap, x: Int, filled: Int, fanRow: Int?, celsius: Double?, palette: StylePalette, heat: HeatInk
    ) {
        let height = picture.height, pitch = Self.pitch(state.style)
        let body = PixelBitmap.word(StylePalette.mix(heat.color(celsius), into: palette.ground, 0.34))
        let rim = PixelBitmap.word(heat.color(celsius)), rest = PixelBitmap.word(palette.track)
        for step in 0..<pitch {
            for row in 0..<(filled * pitch) {
                let isRim = row >= (filled - 1) * pitch
                picture.put(x + step, height - 1 - row, word: isRim ? rim : body)
            }
            if filled == 0 { picture.put(x + step, height - 1, word: rest) }
            if let fanRow, (x / pitch) % 2 == 0 {
                picture.put(x + step, height - 1 - fanRow * pitch, word: PixelBitmap.word(palette.label))
            }
        }
    }

    private func mark(_ picture: inout PixelBitmap, x: Int, y: Int, size: Int, word: UInt32) {
        for down in 0..<size { for across in 0..<size { picture.put(x + across, y + down, word: word) } }
    }
}

/// A series spread over another number of columns.
enum TrailSeries {
    /// Between two readings the value is interpolated. A hole stays a hole, and
    /// a peak is never lost when there is less room than readings.
    static func fit(_ series: [Double?], to width: Int) -> [Double?] {
        guard width > 0 else { return [] }
        guard series.count > 1 else { return [Double?](repeating: series.first ?? nil, count: width) }
        if series.count == width { return series }
        if series.count > width {
            return (0..<width).map { x in
                let from = x * series.count / width, to = max(from + 1, (x + 1) * series.count / width)
                return series[from..<to].compactMap(\.self).max()
            }
        }
        return (0..<width).map { x in
            guard width > 1 else { return series.last ?? nil }
            let position = Double(x) / Double(width - 1) * Double(series.count - 1)
            let left = Int(position), right = min(series.count - 1, left + 1)
            guard let from = series[left] else { return series[right] == nil || position - Double(left) < 0.5 ? nil : series[right] }
            guard let to = series[right] else { return position - Double(left) < 0.5 ? from : nil }
            return from + (to - from) * (position - Double(left))
        }
    }
}
