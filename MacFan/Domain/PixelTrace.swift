#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Turns readings into the cells of a pixel grid. Every column covers the full
/// height the line travels inside it, so a one-sample spike is never averaged
/// away and nothing is drawn beyond a recorded value.
enum PixelTrace {
    static let pixel: CGFloat = 2

    /// Drawn and skipped columns.
    struct Dash: Equatable {
        let on: Int
        let off: Int
    }

    /// `points` run from left to right.
    static func line(_ points: [CGPoint], dash: Dash? = nil) -> [CGRect] {
        columns(points).enumerated().compactMap { index, column -> CGRect? in
            if let dash, index % (dash.on + dash.off) >= dash.on { return nil }
            return CGRect(x: column.x, y: column.top, width: pixel, height: column.bottom - column.top)
        }
    }

    /// Everything between the line and `baseline`.
    static func area(_ points: [CGPoint], to baseline: CGFloat) -> [CGRect] {
        columns(points).compactMap { column -> CGRect? in
            guard baseline > column.bottom else { return nil }
            return CGRect(x: column.x, y: column.bottom, width: pixel, height: baseline - column.bottom)
        }
    }

    /// A square marker centred on the cell that holds `center`.
    static func dot(at center: CGPoint, size: CGFloat) -> CGRect {
        CGRect(
            x: (center.x / pixel).rounded(.down) * pixel + pixel / 2 - size / 2,
            y: (center.y / pixel).rounded(.down) * pixel + pixel / 2 - size / 2,
            width: size,
            height: size
        )
    }

    private static func columns(_ points: [CGPoint]) -> [(x: CGFloat, top: CGFloat, bottom: CGFloat)] {
        guard let first = points.first, let last = points.last else { return [] }
        func index(_ x: CGFloat) -> Int { Int((x / pixel).rounded(.down)) }
        let start = index(first.x), count = max(1, index(last.x) - start + 1)
        var lows = [CGFloat](repeating: .infinity, count: count)
        var highs = [CGFloat](repeating: -.infinity, count: count)
        func include(_ y: CGFloat, in column: Int) {
            guard lows.indices.contains(column) else { return }
            lows[column] = min(lows[column], y)
            highs[column] = max(highs[column], y)
        }

        include(first.y, in: 0)
        for (from, to) in zip(points, points.dropFirst()) {
            let width = to.x - from.x
            for column in index(from.x)...max(index(from.x), index(to.x)) {
                guard width > 0 else {
                    include(from.y, in: column - start)
                    include(to.y, in: column - start)
                    continue
                }
                for edge in [max(from.x, CGFloat(column) * pixel), min(to.x, CGFloat(column + 1) * pixel)] {
                    include(from.y + (to.y - from.y) * (edge - from.x) / width, in: column - start)
                }
            }
        }
        return zip(lows, highs).enumerated().compactMap { offset, range -> (x: CGFloat, top: CGFloat, bottom: CGFloat)? in
            guard range.0 <= range.1 else { return nil }
            return (
                CGFloat(start + offset) * pixel,
                (range.0 / pixel).rounded(.down) * pixel,
                (range.1 / pixel).rounded(.down) * pixel + pixel
            )
        }
    }
}
