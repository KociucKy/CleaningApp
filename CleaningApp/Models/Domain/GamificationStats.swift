import Foundation

// MARK: - GamificationStats

@MainActor
struct GamificationStats {
    // MARK: - Types

    @MainActor
    struct Streak {
        let days: Int
        let dates: ClosedRange<Date>
        let completed: Int
    }

    @MainActor
    struct Weekday {
        let date: Date
        let completed: Int
        let remaining: Int
        let skipped: Int

        var total: Int { completed + remaining + skipped }
    }

    @MainActor
    struct Period {
        let buckets: [Bucket]
        let activeDays: Int

        var completed: Int { buckets.reduce(0) { $0 + $1.completed } }
    }

    @MainActor
    struct Bucket: Equatable {
        let date: Date
        let completed: Int
    }

    @MainActor
    struct RoomCompletionID: Hashable {
        let roomID: UUID?
        let recordedName: String?
    }

    @MainActor
    struct RoomCompletions: Identifiable, Equatable {
        let id: RoomCompletionID
        let name: String?
        let completed: Int
    }

    @MainActor
    struct WeeklyCompletions: Equatable {
        let rooms: [RoomCompletions]
        let days: [Bucket]
    }

    @MainActor
    struct RankedTask {
        let id: UUID
        let name: String?
        let completed: Int
        let lastCompletedAt: Date
    }

    // MARK: - Properties

    let activeStreak: Streak?
    let recordStreak: Streak?
    let week: [Weekday]
    let month: Period
    let year: Period
    let mostCompletedTasks: [RankedTask]
    let activityData: [Date: Int]
    let thisWeekCompletions: WeeklyCompletions
    let lastWeekCompletions: WeeklyCompletions

    var currentStreak: Int { activeStreak?.days ?? 0 }
    var longestStreak: Int { recordStreak?.days ?? 0 }
    var tasksThisWeek: Int { week.reduce(0) { $0 + $1.completed } }
    var remainingTasksThisWeek: Int { week.reduce(0) { $0 + $1.remaining } }
    var skippedTasksThisWeek: Int { week.reduce(0) { $0 + $1.skipped } }
    var totalTasksThisWeek: Int { tasksThisWeek + remainingTasksThisWeek + skippedTasksThisWeek }
}
