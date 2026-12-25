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
        let history = completions.filter { $0.completedAt <= now }
        let completionsByDay = completionCounts(in: history, calendar: calendar)
        let remainingByDay = remainingCounts(in: schedule, calendar: calendar)
        let streaks = streaks(for: completionsByDay, today: today, calendar: calendar)

        return GamificationStats(
            activeStreak: streaks.current,
            recordStreak: streaks.longest,
            week: weekdays(
                in: schedule.week, completionsByDay: completionsByDay,
                remainingByDay: remainingByDay, calendar: calendar
            ),
            month: period(
                .month, groupedBy: .day, completionsByDay: completionsByDay, today: today, calendar: calendar
            ),
            year: period(
                .year, groupedBy: .month, completionsByDay: completionsByDay, today: today, calendar: calendar
            ),
            mostCompletedTasks: mostCompletedTasks(in: history, namesByID: schedule.taskNamesByID),
            activityData: activityData(
                weekStart: schedule.week.start, today: today, completionsByDay: completionsByDay, calendar: calendar
            )
        )
    }

    // MARK: - Private

    private static func completionCounts(in history: [CompletedTask], calendar: Calendar) -> [Date: Int] {
        history.reduce(into: [:]) { counts, completion in
            counts[calendar.startOfDay(for: completion.completedAt), default: 0] += 1
        }
    }

    private static func remainingCounts(in schedule: ScheduleReadSnapshot, calendar: Calendar) -> [Date: Int] {
        schedule.entries.reduce(into: [:]) { counts, entry in
            if entry.status == .planned {
                counts[calendar.startOfDay(for: entry.date), default: 0] += 1
            }
        }
    }

    private static func weekdays(
        in week: DateInterval, completionsByDay: [Date: Int], remainingByDay: [Date: Int], calendar: Calendar
    ) -> [GamificationStats.Weekday] {
        (0 ..< 7).compactMap { offset -> GamificationStats.Weekday? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: week.start),
                  date < week.end else { return nil }
            let day = calendar.startOfDay(for: date)
            return GamificationStats.Weekday(
                date: day, completed: completionsByDay[day, default: 0], remaining: remainingByDay[day, default: 0]
            )
        }
    }

    private static func activityData(
        weekStart: Date, today: Date, completionsByDay: [Date: Int], calendar: Calendar
    ) -> [Date: Int] {
        let activityStart = calendar.date(
            byAdding: .weekOfYear, value: 1 - activityWeekCount, to: weekStart
        ) ?? weekStart
        var data: [Date: Int] = [:]
        for offset in 0 ..< activityWeekCount * 7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: activityStart) else { continue }
            let day = calendar.startOfDay(for: date)
            if day > today { break }
            data[day] = completionsByDay[day, default: 0]
        }
        return data
    }

    private static func streaks(
        for counts: [Date: Int], today: Date, calendar: Calendar
    ) -> (current: GamificationStats.Streak?, longest: GamificationStats.Streak?) {
        let days = counts.keys.sorted()
        guard let firstDay = days.first else { return (nil, nil) }
        var start = firstDay
        var previousDay = firstDay
        var length = 1
        var completed = counts[firstDay, default: 0]
        var longest = GamificationStats.Streak(days: 1, dates: firstDay ... firstDay, completed: completed)
        for day in days.dropFirst() {
            if calendar.dateInterval(of: .day, for: previousDay)?.end == day {
                length += 1
                completed += counts[day, default: 0]
            } else {
                start = day
                length = 1
                completed = counts[day, default: 0]
            }
            if length > longest.days {
                longest = GamificationStats.Streak(days: length, dates: start ... day, completed: completed)
            }
            previousDay = day
        }

        let yesterday = calendar.date(byAdding: .day, value: -1, to: today).map { calendar.startOfDay(for: $0) }
        let isCurrent = previousDay == today || previousDay == yesterday
        let current = isCurrent
            ? GamificationStats.Streak(days: length, dates: start ... previousDay, completed: completed)
            : nil
        return (current, longest)
    }

    private static func period(
        _ unit: Calendar.Component, groupedBy bucketUnit: Calendar.Component,
        completionsByDay: [Date: Int], today: Date, calendar: Calendar
    ) -> GamificationStats.Period {
        guard let interval = calendar.dateInterval(of: unit, for: today) else {
            return GamificationStats.Period(buckets: [], activeDays: 0)
        }
        var bucketCounts: [Date: Int] = [:]
        var activeDays = 0
        for (day, count) in completionsByDay where day >= interval.start && day <= today {
            if let bucket = calendar.dateInterval(of: bucketUnit, for: day)?.start {
                bucketCounts[bucket, default: 0] += count
                activeDays += 1
            }
        }

        var buckets: [GamificationStats.Bucket] = []
        var date = interval.start
        while date <= today {
            buckets.append(GamificationStats.Bucket(date: date, completed: bucketCounts[date, default: 0]))
            guard let next = calendar.dateInterval(of: bucketUnit, for: date)?.end, next > date else { break }
            date = next
        }
        return GamificationStats.Period(buckets: buckets, activeDays: activeDays)
    }

    private static func mostCompletedTasks(
        in history: [CompletedTask], namesByID: [UUID: String]
    ) -> [GamificationStats.RankedTask] {
        let grouped = Dictionary(grouping: history, by: \.taskId)
        let rankings: [GamificationStats.RankedTask] = grouped.compactMap { id, records in
            guard let last = records.max(by: { $0.completedAt < $1.completedAt }) else { return nil }
            let lastNamed = records.lazy.filter { $0.taskName != nil }
                .max(by: { $0.completedAt < $1.completedAt })
            return GamificationStats.RankedTask(
                id: id, name: namesByID[id] ?? lastNamed?.taskName,
                completed: records.count, lastCompletedAt: last.completedAt
            )
        }
        return Array(rankings.sorted { lhs, rhs in
            if lhs.completed != rhs.completed { return lhs.completed > rhs.completed }
            if lhs.lastCompletedAt != rhs.lastCompletedAt { return lhs.lastCompletedAt > rhs.lastCompletedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }.prefix(3))
    }
}
