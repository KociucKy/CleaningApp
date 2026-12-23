import Foundation

// MARK: - GamificationStats

@MainActor
struct GamificationStats {
    let currentStreak: Int
    let longestStreak: Int
    let tasksThisWeek: Int
    let totalTasksThisWeek: Int
    let activityData: [Date: Int]
}
