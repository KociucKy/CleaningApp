import Foundation

// MARK: - GamificationService

@MainActor
enum GamificationService {
    // MARK: - Properties

    private static let activityWeekCount = 12
    private static let rankedTaskLimit = 3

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
        guard let records = streakRecords(for: counts, calendar: calendar) else { return (nil, nil) }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today).map { calendar.startOfDay(for: $0) }
        let lastDay = records.latest.dates.upperBound
        let current = lastDay == today || lastDay == yesterday ? records.latest : nil
        return (current, records.longest)
    }

    private static func streakRecords(
        for counts: [Date: Int], calendar: Calendar
    ) -> (latest: GamificationStats.Streak, longest: GamificationStats.Streak)? {
        let days = counts.keys.sorted()
        guard let firstDay = days.first else { return nil }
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

        let latest = GamificationStats.Streak(days: length, dates: start ... previousDay, completed: completed)
        return (latest, longest)
    }

    private static func period(
        _ unit: Calendar.Component, groupedBy bucketUnit: Calendar.Component,
        completionsByDay: [Date: Int], today: Date, calendar: Calendar
    ) -> GamificationStats.Period {
        guard let interval = calendar.dateInterval(of: unit, for: today) else {
            return GamificationStats.Period(buckets: [], activeDays: 0)
        }
        let totals = periodCounts(
            in: interval, groupedBy: bucketUnit, completionsByDay: completionsByDay, through: today, calendar: calendar
        )
        let buckets = periodBuckets(
            in: interval, groupedBy: bucketUnit, counts: totals.counts, through: today, calendar: calendar
        )
        return GamificationStats.Period(buckets: buckets, activeDays: totals.activeDays)
    }

    private static func periodCounts(
        in interval: DateInterval, groupedBy bucketUnit: Calendar.Component,
        completionsByDay: [Date: Int], through today: Date, calendar: Calendar
    ) -> (counts: [Date: Int], activeDays: Int) {
        var bucketCounts: [Date: Int] = [:]
        var activeDays = 0
        for (day, count) in completionsByDay where day >= interval.start && day <= today {
            if let bucket = calendar.dateInterval(of: bucketUnit, for: day)?.start {
                bucketCounts[bucket, default: 0] += count
                activeDays += 1
            }
        }
        return (bucketCounts, activeDays)
    }

    private static func periodBuckets(
        in interval: DateInterval, groupedBy bucketUnit: Calendar.Component,
        counts: [Date: Int], through today: Date, calendar: Calendar
    ) -> [GamificationStats.Bucket] {
        var buckets: [GamificationStats.Bucket] = []
        var date = interval.start
        while date <= today {
            buckets.append(GamificationStats.Bucket(date: date, completed: counts[date, default: 0]))
            guard let next = calendar.dateInterval(of: bucketUnit, for: date)?.end, next > date else { break }
            date = next
        }
        return buckets
    }

    private static func mostCompletedTasks(
        in history: [CompletedTask], namesByID: [UUID: String]
    ) -> [GamificationStats.RankedTask] {
        let grouped = Dictionary(grouping: history, by: \.taskId)
        let rankings = grouped.compactMap { id, records in
            rankedTask(id: id, records: records, currentName: namesByID[id])
        }
        return Array(rankings.sorted { ranksBefore($0, $1) }.prefix(rankedTaskLimit))
    }

    private static func rankedTask(
        id: UUID, records: [CompletedTask], currentName: String?
    ) -> GamificationStats.RankedTask? {
        guard let last = records.max(by: { $0.completedAt < $1.completedAt }) else { return nil }
        let lastNamed = records.lazy.filter { $0.taskName != nil }
            .max(by: { $0.completedAt < $1.completedAt })
        return GamificationStats.RankedTask(
            id: id, name: currentName ?? lastNamed?.taskName,
            completed: records.count, lastCompletedAt: last.completedAt
        )
    }

    private static func ranksBefore(_ lhs: GamificationStats.RankedTask, _ rhs: GamificationStats.RankedTask) -> Bool {
        if lhs.completed != rhs.completed { return lhs.completed > rhs.completed }
        if lhs.lastCompletedAt != rhs.lastCompletedAt { return lhs.lastCompletedAt > rhs.lastCompletedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
