import SwiftUI

// MARK: - HomeActivityDetailsView

@MainActor
struct HomeActivityDetailsView: View {
    // MARK: - Properties

    let metric: HomeActivityMetric
    let stats: GamificationStats
    let colors: HomeActivityCardColors

    // MARK: - Body

    var body: some View {
        switch metric {
        case .currentStreak:
            HomeActivityStreakDetailsView(streak: stats.activeStreak, emptyMessage: "home.activity.start_streak")
        case .longestStreak:
            HomeActivityStreakDetailsView(streak: stats.recordStreak, emptyMessage: "home.activity.no_streak_record")
        case .week:
            HomeActivityWeekDetailsView(stats: stats)
        case .month:
            HomeActivityPeriodDetailsView(period: stats.month, unit: .day, colors: colors)
        case .year:
            HomeActivityPeriodDetailsView(period: stats.year, unit: .month, colors: colors)
        case .mostCompleted:
            HomeActivityRankedTasksView(tasks: stats.mostCompletedTasks)
        }
    }
}
