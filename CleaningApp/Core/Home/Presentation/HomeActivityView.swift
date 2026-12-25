import Charts
import SwiftUI
import FulhamKit

// MARK: - HomeActivityView

@MainActor
struct HomeActivityView: View {
    // MARK: - Types

    @MainActor
    private enum Metric: CaseIterable {
        case currentStreak
        case longestStreak
        case week
        case month
        case year
        case mostCompleted

        var appearance: Appearance {
            switch self {
            case .currentStreak: .init(title: "home.activity.current_streak", icon: "flame.fill", color: .orange)
            case .longestStreak: .init(title: "home.activity.longest_streak", icon: "medal.fill", color: .teal)
            case .week: .init(title: "home.activity.this_week", icon: "calendar", color: .accentColor)
            case .month: .init(title: "home.activity.this_month", icon: "calendar", color: .blue)
            case .year: .init(title: "home.activity.this_year", icon: "chart.bar.xaxis", color: .indigo)
            case .mostCompleted: .init(title: "home.activity.most_completed", icon: "star.fill", color: .brown)
            }
        }

        var isFullWidth: Bool { self == .week || self == .mostCompleted }
    }

    @MainActor
    private struct Appearance {
        let title: LocalizedStringKey
        let icon: String
        let color: Color
    }

    // MARK: - Properties

    let stats: GamificationStats
    @State private var expandedMetric: Metric?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var chartHeight = 120.0

    // MARK: - Body

    var body: some View {
        HomeActivityGridLayout(singleColumn: dynamicTypeSize >= .xxxLarge) {
            ForEach(Metric.allCases, id: \.self) { metric in
                card(metric)
                    .layoutValue(
                        key: HomeActivityGridLayout.FullWidth.self,
                        value: metric.isFullWidth || expandedMetric == metric
                    )
                    .zIndex(expandedMetric == metric ? 1 : 0)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Cards

    private func card(_ metric: Metric) -> some View {
        let appearance = metric.appearance
        let foregroundAccent = accentInk(appearance.color)
        let isExpanded = expandedMetric == metric
        let shape = RoundedRectangle(cornerRadius: 14)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                toggle(metric)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: appearance.icon)
                            .foregroundStyle(foregroundAccent)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(secondaryInk)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .accessibilityHidden(true)
                    Text(appearance.title)
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    summary(for: metric)
                        .font(metric == .mostCompleted ? .headline : .title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isExpanded ? Text("home.activity.expanded") : Text("home.activity.collapsed"))

            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    details(for: metric)
                }
                .font(.subheadline)
                .foregroundStyle(primaryInk, secondaryInk)
                .padding([.horizontal, .bottom], 12)
                .transition(.opacity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { cardSurface(appearance.color) }
        .clipShape(shape)
    }

    private func toggle(_ metric: Metric) {
        var transaction = Transaction(animation: reduceMotion ? nil : .smooth(duration: 0.35))
        transaction.disablesAnimations = reduceMotion
        withTransaction(transaction) {
            expandedMetric = expandedMetric == metric ? nil : metric
        }
    }

    private func summary(for metric: Metric) -> Text {
        switch metric {
        case .currentStreak:
            Text("\(stats.currentStreak) days")
        case .longestStreak:
            Text("\(stats.longestStreak) days")
        case .week:
            if stats.totalTasksThisWeek > 0 {
                Text("\(stats.tasksThisWeek) of \(stats.totalTasksThisWeek) completed")
            } else {
                Text("home.activity.no_weekly_tasks")
            }
        case .month:
            Text("\(stats.month.completed) completed")
        case .year:
            Text("\(stats.year.completed) completed")
        case .mostCompleted:
            stats.mostCompletedTasks.first.map(taskName) ?? Text("home.activity.no_completions")
        }
    }

    // MARK: - Details

    @ViewBuilder
    private func details(for metric: Metric) -> some View {
        switch metric {
        case .currentStreak:
            streakDetails(stats.activeStreak, emptyMessage: "home.activity.start_streak")
        case .longestStreak:
            streakDetails(stats.recordStreak, emptyMessage: "home.activity.no_streak_record")
        case .week:
            weeklyDetails
        case .month:
            periodDetails(stats.month, unit: .day)
        case .year:
            periodDetails(stats.year, unit: .month)
        case .mostCompleted:
            rankedTasks
        }
    }

    @ViewBuilder
    private func streakDetails(_ streak: GamificationStats.Streak?, emptyMessage: LocalizedStringKey) -> some View {
        if let streak {
            dateRange(streak.dates)
                .fontWeight(.medium)
            LabeledContent("home.activity.completed_tasks", value: streak.completed.formatted())
        } else {
            Text(emptyMessage)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var weeklyDetails: some View {
        if let first = stats.week.first, let last = stats.week.last {
            dateRange(first.date ... last.date)
                .fontWeight(.medium)
        }
        if stats.totalTasksThisWeek > 0 {
            LabeledContent("home.activity.remaining", value: stats.remainingTasksThisWeek.formatted())
            ForEach(stats.week, id: \.date) { day in
                LabeledContent {
                    if day.total > 0 {
                        Text("\(day.completed) of \(day.total) completed")
                            .monospacedDigit()
                    } else {
                        Text("home.activity.no_weekly_tasks")
                    }
                } label: {
                    Text(day.date, format: .dateTime.weekday(.abbreviated))
                }
            }
        }
    }

    @ViewBuilder
    private func periodDetails(_ period: GamificationStats.Period, unit: Calendar.Component) -> some View {
        if period.completed > 0 {
            LabeledContent("home.activity.active_days", value: period.activeDays.formatted())
            Chart(period.buckets, id: \.date) { bucket in
                BarMark(
                    x: .value(String(localized: "home.activity.date_axis"), bucket.date, unit: unit),
                    y: .value(String(localized: "home.activity.completed_tasks"), bucket.completed)
                )
                .foregroundStyle(accentInk(unit == .month ? .indigo : .blue))
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) {
                    AxisValueLabel(format: unit == .month ? .dateTime.month(.abbreviated) : .dateTime.day())
                }
            }
            .frame(height: chartHeight)
        } else {
            Text("home.activity.no_period_completions")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var rankedTasks: some View {
        if let leader = stats.mostCompletedTasks.first {
            Text("home.activity.all_time")
                .fontWeight(.medium)
            ForEach(stats.mostCompletedTasks, id: \.id) { task in
                LabeledContent {
                    Text(task.completed, format: .number)
                        .monospacedDigit()
                } label: {
                    taskName(task)
                }
            }
            LabeledContent {
                Text(leader.lastCompletedAt, format: .dateTime.month(.abbreviated).day().year())
            } label: {
                Text("home.activity.last_completed")
            }
        } else {
            Text("home.activity.no_period_completions")
                .foregroundStyle(.secondary)
        }
    }

    private func taskName(_ task: GamificationStats.RankedTask) -> Text {
        task.name.map { Text(verbatim: $0) } ?? Text("home.activity.unknown_task")
    }

    private func dateRange(_ range: ClosedRange<Date>) -> Text {
        if range.lowerBound == range.upperBound {
            Text(range.lowerBound, format: .dateTime.month(.abbreviated).day().year())
        } else {
            Text(
                range.lowerBound ..< range.upperBound,
                format: Date.IntervalFormatStyle(date: .abbreviated, time: .omitted)
            )
        }
    }
}

// MARK: - Card Colors

private extension HomeActivityView {
    var secondaryInk: Color {
        guard colorScheme == .light else { return Color(uiColor: .secondaryLabel) }
        return .primary.opacity(colorSchemeContrast == .increased ? 0.94 : 0.64)
    }

    var primaryInk: Color {
        guard colorScheme == .light, colorSchemeContrast != .increased else { return .primary }
        return .primary.opacity(0.78)
    }

    func cardSurface(_ color: Color) -> some View {
        let base = Color(uiColor: .secondarySystemGroupedBackground)
        let surface = colorScheme == .light ? base.mix(with: Color(uiColor: .systemGray5), by: 0.55) : base
        return surface
            .overlay(color.opacity(colorScheme == .light ? 0.13 : 0.10))
            .allowsHitTesting(false)
    }

    func accentInk(_ color: Color) -> Color {
        guard colorScheme == .light else { return color }
        return color.mix(with: .gray, by: 0.20).mix(with: .black, by: 0.28)
    }
}

// MARK: - Preview

#Preview("Activity") {
    let calendar = Calendar.current
    let now = Date()
    let today = calendar.startOfDay(for: now)
    let room = Room(name: "Kitchen", kind: .kitchen)
    let tasks = ["Wipe counters", "Sweep kitchen", "Clean sink"].map {
        RoomTask(name: $0, roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
    }
    let history = (0 ..< 365).compactMap { offset -> CompletedTask? in
        guard offset < 5 || (15 ... 28).contains(offset) || offset.isMultiple(of: 3),
              let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
        let task = tasks[offset % tasks.count]
        return CompletedTask(taskId: task.id, taskName: task.name, completedAt: day)
    }
    let snapshot = try? ScheduleReadService.makeSnapshot(input: .init(
        today: now, calendar: calendar, rooms: [room], tasks: tasks, occurrences: [], completions: history
    ))
    return List {
        if let snapshot {
            let stats = GamificationService.makeStats(
                completions: history, schedule: snapshot, now: now, calendar: calendar
            )
            Section("home.activity.summary_title") {
                HomeActivityView(stats: stats)
            }
            .removeListRowFormatting()
            Section("home.activity.title") {
                HomeActivityHeatmapView(activityData: stats.activityData)
                    .padding(.vertical, 6)
            }
        }
    }
}
