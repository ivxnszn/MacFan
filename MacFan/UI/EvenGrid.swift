import SwiftUI

/// Equal cards in full rows, each row as tall as its tallest card. The few
/// cards of a page are always in the hierarchy, so VoiceOver finds them before
/// they are scrolled into view.
struct EvenGrid: Layout {
    let minimum: CGFloat
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = self.width(for: proposal, subviews: subviews)
        let rows = self.rows(width: width, subviews: subviews)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            for (column, card) in row.cards.enumerated() {
                card.place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (row.cell + spacing), y: y),
                    proposal: ProposedViewSize(width: row.cell, height: row.height)
                )
            }
            y += row.height + spacing
        }
    }

    // The grid lines up by its frame. By default SwiftUI places every card a
    // second time to look for guides inside them.
    func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGFloat? { nil }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGFloat? { nil }

    private struct Row {
        let cards: Subviews
        let cell: CGFloat
        let height: CGFloat
    }

    /// Cards of a shorter last row grow to fill it.
    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        let columns = EvenGridRules.columns(count: subviews.count, width: width, minimum: minimum, spacing: spacing)
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            let cards = subviews[start..<min(start + columns, subviews.count)]
            let cell = max(0, (width - spacing * CGFloat(cards.count - 1)) / CGFloat(cards.count))
            let height = cards.map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
            return Row(cards: cards, cell: cell, height: height)
        }
    }

    private func width(for proposal: ProposedViewSize, subviews: Subviews) -> CGFloat {
        if let width = proposal.width, width.isFinite { return width }
        return max(0, CGFloat(subviews.count) * (minimum + spacing) - spacing)
    }
}
