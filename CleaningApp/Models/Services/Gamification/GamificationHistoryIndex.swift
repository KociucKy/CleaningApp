import Foundation

// MARK: - GamificationHistoryIndex

@MainActor
final class GamificationHistoryIndex {
    // MARK: - Types

    @MainActor
    private struct TaskHistory {
        var completions: [CompletedTask] = []
        var namedCompletions: [CompletedTask] = []

        mutating func insert(_ completion: CompletedTask) {
            Self.insert(completion, into: &completions)
            if completion.taskName != nil { Self.insert(completion, into: &namedCompletions) }
        }

        mutating func remove(_ completion: CompletedTask) {
            Self.remove(completion, from: &completions)
            if completion.taskName != nil { Self.remove(completion, from: &namedCompletions) }
        }

        private static func insert(_ completion: CompletedTask, into items: inout [CompletedTask]) {
            items.insert(completion, at: GamificationHistoryIndex.insertionIndex(in: items, for: completion))
        }

        private static func remove(_ completion: CompletedTask, from items: inout [CompletedTask]) {
            let index = GamificationHistoryIndex.insertionIndex(in: items, for: completion)
            items.remove(at: index)
        }
    }

    // MARK: - Properties

    private var records: [UUID: CompletedTask]
    private var calendar: Calendar
    private var now: Date
    private var counts: [Date: Int] = [:]
    private var tasks: [UUID: TaskHistory] = [:]
    private var pending: [CompletedTask] = []
    private var streakIndex: ActivityStreakIndex?

    // MARK: - Init

    init(completions: [CompletedTask], now: Date, calendar: Calendar) {
        records = completions.reduce(into: [:]) { $0[$1.id] = $1 }
        self.now = now
        self.calendar = Self.fixedCalendar(calendar)
        rebuild()
    }

    // MARK: - Methods

    func update(now: Date, calendar: Calendar) {
        let calendar = Self.fixedCalendar(calendar)
        if self.calendar != calendar || now < self.now {
            self.calendar = calendar
            self.now = now
            rebuild()
            return
        }
        self.now = now
        let readyCount = pending.prefix { $0.completedAt <= now }.count
        if readyCount > 0 {
            let ready = Array(pending.prefix(readyCount))
            pending.removeFirst(readyCount)
            for completion in ready { addActive(completion) }
        }
    }

    func apply(inserting: CompletedTask?, deleting: CompletedTask?, updating: CompletedTask?) {
        if let inserting { replace(inserting) }
        if let deleting { remove(id: deleting.id) }
        if let updating { replace(updating) }
    }

    func makeStats(schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar) -> GamificationStats {
        update(now: now, calendar: calendar)
        let rankings = tasks.compactMap { id, history -> GamificationStats.RankedTask? in
            guard let last = history.completions.last else { return nil }
            return GamificationStats.RankedTask(
                id: id, name: schedule.taskNamesByID[id] ?? history.namedCompletions.last?.taskName,
                completed: history.completions.count, lastCompletedAt: last.completedAt
            )
        }
        let streaks: (current: GamificationStats.Streak?, longest: GamificationStats.Streak?) =
            streakIndex?.streaks(today: self.calendar.startOfDay(for: now)) ?? (nil, nil)
        let weeklyCompletions = tasks.values.lazy.flatMap { history in
            history.completions.reversed()
                .lazy.prefix { $0.completedAt >= schedule.week.start }
                .filter { $0.completedAt < schedule.week.end }
        }
        let history = GamificationService.History(
            completionsByDay: counts, currentStreak: streaks.current, longestStreak: streaks.longest,
            rankings: GamificationService.rankedTasks(rankings),
            weeklyRoomCompletions: GamificationService.roomCompletions(in: weeklyCompletions, schedule: schedule)
        )
        return GamificationService.makeStats(schedule: schedule, now: now, calendar: calendar, history: history)
    }

    // MARK: - Private

    private func rebuild() {
        counts = [:]
        tasks = [:]
        pending = []
        streakIndex = nil
        for completion in records.values.sorted(by: Self.precedes) {
            if completion.completedAt <= now {
                addActive(completion)
            } else {
                pending.append(completion)
            }
        }
        streakIndex = ActivityStreakIndex(counts: counts, calendar: calendar)
    }

    private func replace(_ completion: CompletedTask) {
        remove(id: completion.id)
        records[completion.id] = completion
        if completion.completedAt <= now {
            addActive(completion)
        } else {
            pending.insert(completion, at: Self.insertionIndex(in: pending, for: completion))
        }
    }

    private func remove(id: UUID) {
        guard let old = records.removeValue(forKey: id) else { return }
        if old.completedAt > now {
            pending.remove(at: Self.insertionIndex(in: pending, for: old))
            return
        }
        tasks[old.taskId]?.remove(old)
        if tasks[old.taskId]?.completions.isEmpty == true {
            tasks.removeValue(forKey: old.taskId)
        }
        changeCount(for: old.completedAt, by: -1)
    }

    private func addActive(_ completion: CompletedTask) {
        tasks[completion.taskId, default: TaskHistory()].insert(completion)
        changeCount(for: completion.completedAt, by: 1)
    }

    private func changeCount(for date: Date, by delta: Int) {
        let day = calendar.startOfDay(for: date)
        let oldCount = counts[day, default: 0]
        let newCount = oldCount + delta
        if newCount == 0 {
            counts.removeValue(forKey: day)
        } else {
            counts[day] = newCount
        }
        streakIndex?.update(day: day, oldCount: oldCount, newCount: newCount, counts: counts)
    }

    private static func precedes(_ lhs: CompletedTask, _ rhs: CompletedTask) -> Bool {
        if lhs.completedAt != rhs.completedAt { return lhs.completedAt < rhs.completedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func insertionIndex(in items: [CompletedTask], for completion: CompletedTask) -> Int {
        var lower = 0
        var upper = items.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if precedes(items[middle], completion) { lower = middle + 1 } else { upper = middle }
        }
        return lower
    }

    private static func fixedCalendar(_ calendar: Calendar) -> Calendar {
        var fixed = Calendar(identifier: calendar.identifier)
        fixed.locale = calendar.locale
        fixed.timeZone = calendar.timeZone
        fixed.firstWeekday = calendar.firstWeekday
        fixed.minimumDaysInFirstWeek = calendar.minimumDaysInFirstWeek
        return fixed
    }
}
