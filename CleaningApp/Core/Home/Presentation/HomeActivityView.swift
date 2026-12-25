import Charts
import SwiftUI
import FulhamKit

// MARK: - HomeActivityView

@MainActor
struct HomeActivityView: View {
    // MARK: - Properties

    let stats: GamificationStats
    @State private var expandedMetric: HomeActivityMetric?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var chartHeight = 120.0

    private var cardColors: HomeActivityCardColors {
        HomeActivityCardColors(colorScheme: colorScheme, contrast: colorSchemeContrast)
    }

    // MARK: - Body

    var body: some View {
        HomeActivityGridLayout(singleColumn: dynamicTypeSize >= .xxxLarge) {
            ForEach(HomeActivityMetric.allCases, id: \.self) { metric in
                HomeActivityCardView(
                    metric: metric,
                    summary: summary(for: metric),
                    isExpanded: expandedMetric == metric,
                    colors: cardColors,
                    onToggle: { toggle(metric) },
                    details: { details(for: metric) }
                )
                    .layoutValue(
                        key: HomeActivityGridLayout.FullWidth.self,
                        value: metric.isFullWidth || expandedMetric == metric
                    )
                    .zIndex(expandedMetric == metric ? 1 : 0)
            }
        }
        .padding(.vertical, 6)
    }

    private func toggle(_ metric: HomeActivityMetric) {
        var transaction = Transaction(animation: reduceMotion ? nil : .smooth(duration: 0.35))
        transaction.disablesAnimations = reduceMotion
        withTransaction(transaction) {
            expandedMetric = expandedMetric == metric ? nil : metric
        }
    }

    private func summary(for metric: HomeActivityMetric) -> Text {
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
    private func details(for metric: HomeActivityMetric) -> some View {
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
                .foregroundStyle(cardColors.accentInk(unit == .month ? .indigo : .blue))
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
