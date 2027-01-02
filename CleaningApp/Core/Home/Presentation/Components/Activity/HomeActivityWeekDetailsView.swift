import SwiftUI

// MARK: - HomeActivityWeekDetailsView

@MainActor
struct HomeActivityWeekDetailsView: View {
    // MARK: - Properties

    let stats: GamificationStats

    // MARK: - Body

    var body: some View {
        if let first = stats.week.first, let last = stats.week.last {
            HomeActivityText.dateRange(first.date ... last.date)
                .fontWeight(.medium)
        }
        if stats.totalTasksThisWeek > 0 {
            LabeledContent("home.activity.remaining", value: stats.remainingTasksThisWeek.formatted())
            if stats.skippedTasksThisWeek > 0 {
                LabeledContent("schedule.status.skipped", value: stats.skippedTasksThisWeek.formatted())
            }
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
}
