import SwiftUI

// MARK: - HomeActivityGridLayout

@MainActor
struct HomeActivityGridLayout: Layout {
    // MARK: - Types

    struct FullWidth: LayoutValueKey {
        static let defaultValue = false
    }

    private struct Row {
        let indices: Range<Int>
        let cardWidth: CGFloat
        let height: CGFloat
    }

    // MARK: - Properties

    let singleColumn: Bool
    private let spacing: CGFloat = 10
    private let minimumTwoColumnWidth: CGFloat = 270

    // MARK: - Layout

    /// Layout requirements are nonisolated, even when the layout type is main-actor isolated.
    nonisolated func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout Void) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max()
            ?? 0
        let rows = rows(in: subviews, width: width)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    nonisolated func placeSubviews(
        in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void
    ) {
        var rowTop = bounds.minY
        for row in rows(in: subviews, width: bounds.width) {
            for (column, index) in row.indices.enumerated() {
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (row.cardWidth + spacing), y: rowTop),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: row.cardWidth, height: row.height)
                )
            }
            rowTop += row.height + spacing
        }
    }

    // MARK: - Private

    private nonisolated func rows(in subviews: Subviews, width: CGFloat) -> [Row] {
        let allowsColumns = !singleColumn && width >= minimumTwoColumnWidth
        var index = subviews.startIndex
        var rows: [Row] = []
        while index < subviews.endIndex {
            let next = index + 1
            let pairsWithNext = allowsColumns && next < subviews.endIndex
                && !subviews[index][FullWidth.self] && !subviews[next][FullWidth.self]
            let indices = index ..< (pairsWithNext ? next + 1 : next)
            let cardWidth = pairsWithNext ? (width - spacing) / 2 : width
            let proposal = ProposedViewSize(width: cardWidth, height: nil)
            let height = indices.map { subviews[$0].sizeThatFits(proposal).height }.max() ?? 0
            rows.append(Row(indices: indices, cardWidth: cardWidth, height: height))
            index = indices.upperBound
        }
        return rows
    }
}
