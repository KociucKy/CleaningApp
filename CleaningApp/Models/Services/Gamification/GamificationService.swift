import Foundation

// MARK: - GamificationService

@MainActor
enum GamificationService {
    // MARK: - Properties

    private static let activityWeekCount = 12

    // MARK: - Methods

    static func makeStats(
        completions: [CompletedTask], schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar
    ) -> GamificationStats {
        let today = calendar.startOfDay(for: now)
        var completionsByDay: [Date: Int] = [:]
        var tasksThisWeek = 0
        for completion in completions where completion.completedAt <= now {
            let date = completion.completedAt
            completionsByDay[calendar.startOfDay(for: date), default: 0] += 1
            if date >= schedule.week.start, date < schedule.week.end {
                tasksThisWeek += 1
            }
        }

        let days = completionsByDay.keys.sorted()
        let streaks = streaks(for: days, today: today, calendar: calendar)
        let plannedCount = schedule.entries.filter { $0.status == .planned }.count
        let activityStart = calendar.date(
            byAdding: .weekOfYear, value: 1 - activityWeekCount, to: schedule.week.start
        ) ?? schedule.week.start
        var activityData: [Date: Int] = [:]
        for offset in 0 ..< activityWeekCount * 7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: activityStart) else { continue }
            let day = calendar.startOfDay(for: date)
            if day > today { break }
            activityData[day] = completionsByDay[day, default: 0]
        }

        return GamificationStats(
            currentStreak: streaks.current,
            longestStreak: streaks.longest,
            tasksThisWeek: tasksThisWeek,
            totalTasksThisWeek: tasksThisWeek + plannedCount,
            activityData: activityData
        )
    }

    // MARK: - Private

    private static func streaks(for days: [Date], today: Date, calendar: Calendar) -> (current: Int, longest: Int) {
        var previousDay: Date?
        var length = 0
        var longest = 0
        for day in days {
            if let previousDay, calendar.dateInterval(of: .day, for: previousDay)?.end == day {
                length += 1
            } else {
                length = 1
            }
            longest = max(longest, length)
            previousDay = day
        }

        let yesterday = calendar.date(byAdding: .day, value: -1, to: today).map { calendar.startOfDay(for: $0) }
        let isCurrent = previousDay == today || previousDay == yesterday
        return (isCurrent ? length : 0, longest)
    }
}
