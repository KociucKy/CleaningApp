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
                    details: { HomeActivityDetailsView(metric: metric, stats: stats, colors: cardColors) }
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
            stats.mostCompletedTasks.first.map(HomeActivityText.taskName) ?? Text("home.activity.no_completions")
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
