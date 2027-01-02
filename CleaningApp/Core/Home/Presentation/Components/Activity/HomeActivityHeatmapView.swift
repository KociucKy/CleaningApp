import SwiftUI

// MARK: - HomeActivityHeatmapView

@MainActor
struct HomeActivityHeatmapView: View {
    // MARK: - Properties

    let activityData: [Date: Int]
    @ScaledMetric(relativeTo: .caption) private var tileSize = 22.0
    private let spacing: CGFloat = 4

    // MARK: - Body

    var body: some View {
        let days = activityData.keys.sorted()
        VStack(alignment: .leading, spacing: 8) {
            Text("home.activity.last_twelve_weeks")
                .font(.subheadline.weight(.medium))
                .accessibilityAddTraits(.isHeader)

            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(Array(days.prefix(7)), id: \.self) { date in
                        Text(date, format: .dateTime.weekday(.narrow))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(height: tileSize)
                    }
                }
                .accessibilityHidden(true)

                ScrollView(.horizontal) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(tileSize), spacing: spacing), count: 7),
                              spacing: spacing)
                    {
                        ForEach(days, id: \.self) { date in
                            activityTile(for: date)
                        }
                    }
                }
                .defaultScrollAnchor(.trailing, for: .initialOffset)
                .scrollIndicators(.hidden)
            }

            legend
        }
    }

    // MARK: - Views

    private func activityTile(for date: Date) -> some View {
        let count = activityData[date, default: 0]
        return RoundedRectangle(cornerRadius: 4)
            .fill(activityColor(for: count))
            .frame(width: tileSize, height: tileSize)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).month(.wide).day().year()))
            .accessibilityValue(Text("Completed tasks: \(count)"))
    }

    private var legend: some View {
        HStack(spacing: spacing) {
            Text("home.activity.less")
            ForEach(0 ... 4, id: \.self) { count in
                RoundedRectangle(cornerRadius: 2)
                    .fill(activityColor(for: count))
                    .frame(width: 10, height: 10)
            }
            Text("home.activity.more")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityHidden(true)
    }

    private func activityColor(for count: Int) -> Color {
        guard count > 0 else { return .secondary.opacity(0.16) }
        return .accentColor.opacity(0.25 * Double(min(count, 4)))
    }
}
