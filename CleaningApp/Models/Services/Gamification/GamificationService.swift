import Foundation

// MARK: - GamificationService

@MainActor
enum GamificationService {
    // MARK: - Types

    @MainActor
    struct History {
        let completionsByDay: [Date: Int]
        let currentStreak: GamificationStats.Streak?
        let longestStreak: GamificationStats.Streak?
        let rankings: [GamificationStats.RankedTask]
    }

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
        let streaks = streaks(for: completionsByDay, today: today, calendar: calendar)

        let summary = History(
            completionsByDay: completionsByDay, currentStreak: streaks.current, longestStreak: streaks.longest,
            rankings: mostCompletedTasks(in: history, namesByID: schedule.taskNamesByID)
        )
        return makeStats(schedule: schedule, now: now, calendar: calendar, history: summary) { start in
            history.filter { $0.completedAt >= start }
        }
    }

    static func makeStats(
        schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar, history: History,
        completionsSince: (Date) -> [CompletedTask]
    ) -> GamificationStats {
        let today = calendar.startOfDay(for: now)
        let weekStart = schedule.week.start
        let priorWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart) ?? weekStart
        let recentCompletions = completionsSince(priorWeekStart)

        return GamificationStats(
            activeStreak: history.currentStreak,
            recordStreak: history.longestStreak,
            week: weekdays(in: schedule, calendar: calendar),
            month: period(
                .month, groupedBy: .day, completionsByDay: history.completionsByDay, today: today, calendar: calendar
            ),
            year: period(
                .year, groupedBy: .month, completionsByDay: history.completionsByDay, today: today, calendar: calendar
            ),
            mostCompletedTasks: history.rankings,
            activityData: activityData(
                weekStart: weekStart, today: today,
                completionsByDay: history.completionsByDay, calendar: calendar
            ),
            thisWeekCompletions: weeklyCompletions(
                in: weekStart ..< schedule.week.end, completions: recentCompletions,
                counts: history.completionsByDay, schedule: schedule, calendar: calendar
            ),
            lastWeekCompletions: weeklyCompletions(
                in: priorWeekStart ..< weekStart, completions: recentCompletions,
                counts: history.completionsByDay, schedule: schedule, calendar: calendar
            )
        )
    }

    // MARK: - Private

    private static func weeklyCompletions(
        in week: Range<Date>, completions: [CompletedTask], counts: [Date: Int],
        schedule: ScheduleReadSnapshot, calendar: Calendar
    ) -> GamificationStats.WeeklyCompletions {
        GamificationStats.WeeklyCompletions(
            rooms: roomCompletions(
                in: completions.lazy.filter { week.contains($0.completedAt) }, schedule: schedule
            ),
            days: weekDates(in: week, calendar: calendar).map {
                GamificationStats.Bucket(date: $0, completed: counts[$0, default: 0])
            }
        )
    }

    private static func roomCompletions(
        in completions: some Sequence<CompletedTask>, schedule: ScheduleReadSnapshot
    ) -> [GamificationStats.RoomCompletions] {
        let grouped = Dictionary(grouping: completions) { completion in
            // Older records lack a room ID. Resolve it from the task when it still exists.
            let roomID = completion.roomId ?? schedule.taskRoomIDsByID[completion.taskId]
            return GamificationStats.RoomCompletionID(
                roomID: roomID, recordedName: roomID == nil ? completion.roomName : nil
            )
        }
        return grouped.map { id, records in
            let currentName = id.roomID.flatMap { schedule.roomNamesByID[$0] }
            let name = currentName ?? records.lazy.filter { $0.roomName != nil }.max(by: completionPrecedes)?.roomName
            return GamificationStats.RoomCompletions(id: id, name: name, completed: records.count)
        }.sorted { lhs, rhs in
            if lhs.completed != rhs.completed { return lhs.completed > rhs.completed }
            let leftName = lhs.name ?? ""
            let rightName = rhs.name ?? ""
            if leftName != rightName { return leftName < rightName }
            return (lhs.id.roomID?.uuidString ?? "") < (rhs.id.roomID?.uuidString ?? "")
        }
    }

    private static func completionCounts(in history: [CompletedTask], calendar: Calendar) -> [Date: Int] {
        history.reduce(into: [:]) { counts, completion in
            counts[calendar.startOfDay(for: completion.completedAt), default: 0] += 1
        }
    }

    private static func weekdays(
        in schedule: ScheduleReadSnapshot, calendar: Calendar
    ) -> [GamificationStats.Weekday] {
        let entriesByDay = Dictionary(grouping: schedule.entries) { calendar.startOfDay(for: $0.date) }
        return weekDates(in: schedule.week.start ..< schedule.week.end, calendar: calendar).map { day in
            let entries = entriesByDay[day, default: []]
            return GamificationStats.Weekday(
                date: day,
                completed: entries.count { $0.status == .completed && $0.historyOnlyCompletionID == nil },
                remaining: entries.count { $0.status == .planned },
                skipped: entries.count { $0.status == .skipped }
            )
        }
    }

    private static func weekDates(in week: Range<Date>, calendar: Calendar) -> [Date] {
        (0 ..< 7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: week.lowerBound),
                  date < week.upperBound else { return nil }
            return calendar.startOfDay(for: date)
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
        var day = interval.start
        while day <= today && day < interval.end {
            let count = completionsByDay[day, default: 0]
            if count > 0, let bucket = calendar.dateInterval(of: bucketUnit, for: day)?.start {
                bucketCounts[bucket, default: 0] += count
                activeDays += 1
            }
            guard let next = calendar.dateInterval(of: .day, for: day)?.end, next > day else { break }
            day = next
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
        return rankedTasks(rankings)
    }

    static func rankedTasks(_ tasks: [GamificationStats.RankedTask]) -> [GamificationStats.RankedTask] {
        Array(tasks.sorted { ranksBefore($0, $1) }.prefix(rankedTaskLimit))
    }

    private static func completionPrecedes(_ lhs: CompletedTask, _ rhs: CompletedTask) -> Bool {
        if lhs.completedAt != rhs.completedAt { return lhs.completedAt < rhs.completedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func rankedTask(
        id: UUID, records: [CompletedTask], currentName: String?
    ) -> GamificationStats.RankedTask? {
        guard let last = records.max(by: completionPrecedes) else { return nil }
        let lastNamed = records.lazy.filter { $0.taskName != nil }
            .max(by: completionPrecedes)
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
