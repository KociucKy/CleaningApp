import Charts
import SwiftUI

// MARK: - HomeActivityChartsView

@MainActor
struct HomeActivityChartsView: View {
    // MARK: - Properties

    let rooms: [GamificationStats.RoomCompletions]
    let days: [GamificationStats.Bucket]
    @State private var selectedRoomID: GamificationStats.RoomCompletionID?
    @State private var selectedDate: Date?
    @Environment(\.calendar) private var calendar
    @ScaledMetric(relativeTo: .caption) private var dailyChartHeight = 120.0

    private let roomColors: [Color] = [.blue, .teal, .purple, .orange, .pink, .indigo, .green, .brown]
    private let donutDiameter = 136.0
    private let donutInnerRadius = 0.74

    private var total: Int {
        rooms.reduce(0) { $0 + $1.completed }
    }

    private var selectedRoom: GamificationStats.RoomCompletions? {
        rooms.first { $0.id == selectedRoomID }
    }

    private var selectedDay: GamificationStats.Bucket? {
        days.first { $0.date == selectedDate }
    }

    private var dayBoundaries: [Date] {
        var dates = days.map(\.date)
        if let last = dates.last, let end = calendar.date(byAdding: .day, value: 1, to: last) {
            dates.append(end)
        }
        return dates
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
                    if let day = selectedDay {
                        LabeledContent {
                            Text(day.completed, format: .number)
                                .monospacedDigit()
                        } label: {
                            Text(day.date, format: .dateTime.weekday(.wide))
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, 10)
            }
        }
        .onChange(of: days.first?.date) {
            selectedRoomID = nil
            selectedDate = nil
        }
    }

    // MARK: - Views

    private var donut: some View {
        let selection = selectedRoom
        let count = selection?.completed ?? total
        return Chart(Array(rooms.enumerated()), id: \.element.id) { index, room in
            let opacity = selection == nil || selection?.id == room.id ? 1.0 : 0.3
            SectorMark(
                angle: .value(String(localized: "home.activity.completed_tasks"), room.completed),
                innerRadius: .ratio(donutInnerRadius),
                outerRadius: .ratio(1),
                angularInset: rooms.count > 1 ? 1 : 0
            )
            .foregroundStyle(roomColors[index % roomColors.count].opacity(opacity))
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(.rect)
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard let frame = proxy.plotFrame else { return }
                        selectRoom(at: tap.location, in: geometry[frame], proxy: proxy)
                    })
            }
            .accessibilityHidden(true)
        }
        .frame(width: donutDiameter, height: donutDiameter)
        .overlay {
            Text(count, format: .number)
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: donutDiameter * 0.62)
                .allowsHitTesting(false)
        }
        .accessibilityRepresentation {
            LabeledContent {
                Text(count, format: .number)
            } label: {
                selection.map(roomName) ?? Text("home.activity.completed_tasks")
            }
        }
    }

    private var roomLegend: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rooms.enumerated()), id: \.element.id) { index, room in
                let isSelected = selectedRoomID == room.id
                Button {
                    toggleRoom(room)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "circle.fill")
                            .font(.caption2)
                            .foregroundStyle(roomColors[index % roomColors.count])
                            .accessibilityHidden(true)
                        roomName(room)
                        Spacer(minLength: 8)
                        Text(room.completed, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    .padding(4)
                    .background(isSelected ? Color.secondary.opacity(0.14) : .clear, in: .rect(cornerRadius: 6))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .font(.subheadline)
    }

    private var dailyChart: some View {
        let selection = selectedDay?.date
        return Chart(days, id: \.date) { day in
            BarMark(
                x: .value(String(localized: "home.activity.date_axis"), day.date, unit: .day, calendar: calendar),
                y: .value(String(localized: "home.activity.completed_tasks"), day.completed)
            )
            .foregroundStyle(Color.accentColor.opacity(selection == nil || selection == day.date ? 1 : 0.3))
            .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide)))
            .accessibilityValue(Text(day.completed, format: .number))
        }
        .chartXAxis {
            AxisMarks(values: dayBoundaries) { tick in
                AxisGridLine()
                if tick.index < days.count {
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(minimumStride: 1.0, desiredCount: 4))
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(.rect)
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard let frame = proxy.plotFrame else { return }
                        let plot = geometry[frame]
                        guard plot.contains(tap.location),
                              let date = proxy.value(atX: tap.location.x - plot.minX, as: Date.self),
                              let day = days.first(where: { calendar.isDate($0.date, inSameDayAs: date) })
                        else { return }
                        selectedDate = selectedDate == day.date ? nil : day.date
                    })
            }
            .accessibilityHidden(true)
        }
        .frame(height: dailyChartHeight)
    }

    private func roomName(_ room: GamificationStats.RoomCompletions) -> Text {
        room.name.map { Text(verbatim: $0) } ?? Text("home.activity.charts.unknown_room")
    }

    // MARK: - Actions

    private func toggleRoom(_ room: GamificationStats.RoomCompletions) {
        selectedRoomID = selectedRoomID == room.id ? nil : room.id
    }

    private func selectRoom(at location: CGPoint, in plot: CGRect, proxy: ChartProxy) {
        let radius = min(plot.width, plot.height) / 2
        let distance = hypot(location.x - plot.midX, location.y - plot.midY)
        guard distance <= radius else { return }
        guard distance >= radius * donutInnerRadius else {
            selectedRoomID = nil
            return
        }
        let point = CGPoint(x: location.x - plot.minX, y: location.y - plot.minY)
        guard let value = proxy.value(atAngle: proxy.angle(at: point), as: Double.self) else { return }

        var upperBound = 0.0
        for room in rooms {
            upperBound += Double(room.completed)
            if value < upperBound {
                toggleRoom(room)
                return
            }
        }
    }
}
