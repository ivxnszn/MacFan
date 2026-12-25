import SwiftUI

/// Equal cards in rows that are always shared out evenly, each row as tall as
/// its tallest card. The few cards of a page are always in the hierarchy, so
/// VoiceOver finds them before they are scrolled into view.
struct EvenGrid: Layout {
    let minimum: CGFloat
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = self.width(for: proposal, subviews: subviews)
        let heights = rowHeights(width: width, subviews: subviews)
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let columns = self.columns(width: bounds.width, count: subviews.count)
        let cell = cellWidth(bounds.width, columns: columns)
        var y = bounds.minY
        for (row, height) in rowHeights(width: bounds.width, subviews: subviews).enumerated() {
            for column in 0..<columns where row * columns + column < subviews.count {
                subviews[row * columns + column].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (cell + spacing), y: y),
                    proposal: ProposedViewSize(width: cell, height: height)
                )
            }
            y += height + spacing
        }
    }

    private func width(for proposal: ProposedViewSize, subviews: Subviews) -> CGFloat {
        if let width = proposal.width, width.isFinite { return width }
        return CGFloat(subviews.count) * (minimum + spacing) - spacing
    }

    private func columns(width: CGFloat, count: Int) -> Int {
        EvenGridRules.columns(count: count, width: width, minimum: minimum, spacing: spacing)
    }

    private func cellWidth(_ width: CGFloat, columns: Int) -> CGFloat {
        max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    private func rowHeights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        guard !subviews.isEmpty else { return [] }
        let columns = self.columns(width: width, count: subviews.count)
        let cell = ProposedViewSize(width: cellWidth(width, columns: columns), height: nil)
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)].map { $0.sizeThatFits(cell).height }.max() ?? 0
        }
    }
}
