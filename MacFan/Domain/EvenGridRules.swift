import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Columns for a handful of equal cards. An adaptive grid leaves one card alone
/// on its own row, four cards in three columns for instance; this one shares
/// them out instead.
enum EvenGridRules {
    static func columns(count: Int, width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> Int {
        guard count > 0, width.isFinite else { return max(1, count) }
        let fitting = max(1, min(count, Int((width + spacing) / (minimum + spacing))))
        let rows = (count + fitting - 1) / fitting
        return (count + rows - 1) / rows
    }
}
