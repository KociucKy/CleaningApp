import Charts
import SwiftUI

// MARK: - HomeActivityChartsView

@MainActor
struct HomeActivityChartsView: View {
    // MARK: - Properties

    let rooms: [GamificationStats.RoomCompletions]
    let days: [GamificationStats.Bucket]
    @ScaledMetric(relativeTo: .caption) private var dailyChartHeight = 120.0

    private let roomColors: [Color] = [.blue, .teal, .purple, .orange, .pink, .indigo, .green, .brown]
    private let donutDiameter = 136.0

    private var total: Int {
        rooms.reduce(0) { $0 + $1.completed }
    }

    // MARK: - Body

    var body: some View {
        Section("home.activity.charts.title") {
            if rooms.isEmpty {
                Label("home.activity.charts.empty", systemImage: "chart.bar")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text("home.activity.charts.by_room")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 20) {
                            donut
                            roomLegend.fixedSize(horizontal: true, vertical: false)
                        }
                        VStack(spacing: 16) {
                            donut
                            roomLegend
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 10)

                VStack(alignment: .leading, spacing: 12) {
                    Text("home.activity.charts.by_day")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    dailyChart
                }
                .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Views

    private var donut: some View {
        Chart(Array(rooms.enumerated()), id: \.element.id) { index, room in
            SectorMark(
                angle: .value(String(localized: "home.activity.completed_tasks"), room.completed),
                innerRadius: .ratio(0.74),
                angularInset: rooms.count > 1 ? 1 : 0
            )
            .foregroundStyle(roomColors[index % roomColors.count])
        }
        .frame(width: donutDiameter, height: donutDiameter)
        .overlay {
            Text(total, format: .number)
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: donutDiameter * 0.62)
        }
        .accessibilityRepresentation {
            LabeledContent("home.activity.completed_tasks", value: total.formatted())
        }
    }

    private var roomLegend: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rooms.enumerated()), id: \.element.id) { index, room in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "circle.fill")
                        .font(.caption2)
                        .foregroundStyle(roomColors[index % roomColors.count])
                        .accessibilityHidden(true)
                    room.name.map { Text(verbatim: $0) } ?? Text("home.activity.charts.unknown_room")
                    Spacer(minLength: 8)
                    Text(room.completed, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline)
    }

    private var dailyChart: some View {
        Chart(days, id: \.date) { day in
            BarMark(
                x: .value(
                    String(localized: "home.activity.date_axis"), day.date.formatted(.dateTime.weekday(.abbreviated))
                ),
                y: .value(String(localized: "home.activity.completed_tasks"), day.completed)
            )
            .foregroundStyle(.tint)
            .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide)))
            .accessibilityValue(Text(day.completed, format: .number))
        }
        .chartYAxis {
            AxisMarks(values: .automatic(minimumStride: 1.0, desiredCount: 4))
        }
        .frame(height: dailyChartHeight)
    }
}
