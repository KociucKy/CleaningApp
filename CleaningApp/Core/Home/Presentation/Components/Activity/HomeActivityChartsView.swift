import Charts
import SwiftUI

// MARK: - HomeActivityChartsView

@MainActor
struct HomeActivityChartsView: View {
    // MARK: - Types

    @MainActor
    private enum Week: Hashable {
        case current
        case previous
    }

    // MARK: - Properties

    let thisWeek: GamificationStats.WeeklyCompletions
    let lastWeek: GamificationStats.WeeklyCompletions
    let entranceIndex: Int
    let entranceStartedAt: Date?
    let scrollViewport: CGRect
    @State private var selectedWeek: Week = .current
    @State private var selectedRoomID: GamificationStats.RoomCompletionID?
    @State private var selectedDate: Date?
    @State private var readoutHeight: CGFloat = 0
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var dailyChartHeight = 120.0

    private let roomColors: [Color] = [.blue, .teal, .purple, .orange, .pink, .indigo, .green, .brown]
    private let donutDiameter = 136.0
    private let donutInnerRadius = 0.74

    private var completions: GamificationStats.WeeklyCompletions {
        selectedWeek == .current ? thisWeek : lastWeek
    }

    private var rooms: [GamificationStats.RoomCompletions] {
        completions.rooms.filter { $0.completed > 0 }
    }

    private var days: [GamificationStats.Bucket] {
        completions.days
    }

    private var activeDays: [GamificationStats.Bucket] {
        days.filter { $0.completed > 0 }
    }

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

    private var interactionTransaction: Transaction {
        var transaction = Transaction(animation: reduceMotion ? nil : .smooth(duration: 0.32))
        transaction.disablesAnimations = reduceMotion
        return transaction
    }

    // MARK: - Body

    var body: some View {
        Section("home.activity.charts.title") {
            VStack(alignment: .leading, spacing: 0) {
                Picker("home.activity.charts.period", selection: Binding(get: { selectedWeek }, set: selectWeek)) {
                    Text("home.activity.this_week").tag(Week.current)
                    Text("home.activity.last_week").tag(Week.previous)
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)
                .modifier(entrance(offset: 0))

                Divider().padding(.top, 8)
                roomChart
                    .padding(.vertical, 10)
                    .modifier(entrance(offset: 1))
                    .transition(.opacity)

                Divider()
                dailyChartSection
                    .padding(.vertical, 10)
                    .modifier(entrance(offset: 2))
                    .transition(.opacity)
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        .listSectionMargins(.horizontal, 16)
        .onChange(of: thisWeek.days.first?.date) {
            clearSelections()
        }
    }
}

// MARK: - Charts

private extension HomeActivityChartsView {
    var roomChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("home.activity.charts.by_room")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if rooms.isEmpty {
                chartPlaceholder("home.activity.charts.empty", symbol: "chart.pie")
            } else if let room = rooms.first, rooms.count == 1 {
                LabeledContent {
                    Text(room.completed, format: .number).monospacedDigit()
                } label: {
                    roomName(room)
                }
                chartPlaceholder("home.activity.charts.one_room", symbol: "chart.pie")
            } else {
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
        }
    }

    var dailyChartSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("home.activity.charts.by_day")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if activeDays.isEmpty {
                chartPlaceholder("home.activity.charts.empty", symbol: "chart.bar")
                    .padding(.top, 12)
            } else if let day = activeDays.first, activeDays.count == 1 {
                dayReadout(for: day)
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                    .padding(.top, 12)
                chartPlaceholder("home.activity.charts.one_day", symbol: "chart.bar")
                    .padding(.top, 8)
            } else {
                dailyChart
                    .id(selectedWeek)
                    .transition(.opacity)
                    .padding(.top, 12)
                dailyReadout
            }
        }
    }

    func chartPlaceholder(_ message: LocalizedStringKey, symbol: String) -> some View {
        Label {
            Text(message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .font(.subheadline)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.secondary)
    }

    var donut: some View {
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
            .foregroundStyle(roomColors[index % roomColors.count])
            .opacity(opacity)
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
                .contentTransition(.numericText(value: Double(count)))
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

    var roomLegend: some View {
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
                            .contentTransition(.numericText(value: Double(room.completed)))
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

    var dailyChart: some View {
        let selection = selectedDay?.date
        return Chart(days, id: \.date) { day in
            BarMark(
                x: .value(String(localized: "home.activity.date_axis"), day.date, unit: .day, calendar: calendar),
                y: .value(String(localized: "home.activity.completed_tasks"), day.completed)
            )
            .foregroundStyle(.tint)
            .opacity(selection == nil || selection == day.date ? 1 : 0.3)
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
                        withTransaction(interactionTransaction) {
                            selectedDate = selectedDate == day.date ? nil : day.date
                        }
                    })
            }
            .accessibilityHidden(true)
        }
        .frame(height: dailyChartHeight)
    }

    func roomName(_ room: GamificationStats.RoomCompletions) -> Text {
        room.name.map { Text(verbatim: $0) } ?? Text("home.activity.charts.unknown_room")
    }

    func entrance(offset: Int) -> HomeListEntranceModifier {
        HomeListEntranceModifier(
            index: entranceIndex + offset, startedAt: entranceStartedAt, scrollViewport: scrollViewport
        )
    }
}

// MARK: - Daily Readout

private extension HomeActivityChartsView {
    var dailyReadout: some View {
        ZStack {
            ForEach(days, id: \.date) { day in
                dayReadout(for: day)
                    .hidden()
                    .accessibilityHidden(true)
            }

            if let day = selectedDay {
                dayReadout(for: day)
                    .accessibilityElement(children: .combine)
                    .transition(.opacity.combined(with: .offset(y: 4)))
            }
        }
        .font(.subheadline)
        .padding(.top, 12)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            readoutHeight = height
        }
        .frame(height: selectedDay == nil ? 0 : readoutHeight, alignment: .top)
        .clipped()
        .accessibilityHidden(selectedDay == nil)
    }

    func dayReadout(for day: GamificationStats.Bucket) -> some View {
        LabeledContent {
            Text(day.completed, format: .number)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(day.completed)))
        } label: {
            Text(day.date, format: .dateTime.weekday(.wide))
                .contentTransition(.opacity)
        }
    }

    // MARK: - Actions

    private func selectWeek(_ week: Week) {
        guard selectedWeek != week else { return }
        withTransaction(interactionTransaction) {
            selectedWeek = week
            clearSelections()
        }
    }

    func clearSelections() {
        selectedRoomID = nil
        selectedDate = nil
    }

    func toggleRoom(_ room: GamificationStats.RoomCompletions) {
        withTransaction(interactionTransaction) {
            selectedRoomID = selectedRoomID == room.id ? nil : room.id
        }
    }

    func selectRoom(at location: CGPoint, in plot: CGRect, proxy: ChartProxy) {
        let radius = min(plot.width, plot.height) / 2
        let distance = hypot(location.x - plot.midX, location.y - plot.midY)
        guard distance <= radius else { return }
        guard distance >= radius * donutInnerRadius else {
            withTransaction(interactionTransaction) {
                selectedRoomID = nil
            }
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
