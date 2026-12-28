import Foundation

// MARK: - ActivityStreakIndex

@MainActor
final class ActivityStreakIndex {
    // MARK: - Types

    private struct Run {
        let start: Date
        let end: Date
        let days: Int
        let completed: Int

        var streak: GamificationStats.Streak {
            GamificationStats.Streak(days: days, dates: start ... end, completed: completed)
        }
    }

    // MARK: - Properties

    private let calendar: Calendar
    private var runs: [Run] = []
    private var rankedRuns: [Run] = []

    // MARK: - Init

    init(counts: [Date: Int], calendar: Calendar) {
        self.calendar = calendar
        for day in counts.keys.sorted() {
            if let last = runs.last, nextDay(after: last.end) == day {
                runs[runs.count - 1] = Run(
                    start: last.start, end: day, days: last.days + 1,
                    completed: last.completed + counts[day, default: 0]
                )
            } else {
                runs.append(Run(start: day, end: day, days: 1, completed: counts[day, default: 0]))
            }
        }
        rankedRuns = runs.sorted(by: ranksBefore)
    }

    // MARK: - Methods

    func streaks(today: Date) -> (current: GamificationStats.Streak?, longest: GamificationStats.Streak?) {
        guard let latest = runs.last else { return (nil, nil) }
        let current = latest.end == today || nextDay(after: latest.end) == today ? latest.streak : nil
        return (current, rankedRuns.first?.streak)
    }

    /// The counts dictionary already includes the change to this day.
    func update(day: Date, oldCount: Int, newCount: Int, counts: [Date: Int]) {
        let insertion = Self.insertionIndex(in: runs) { $0.start <= day }
        let containing = insertion > 0 && runs[insertion - 1].end >= day ? runs[insertion - 1] : nil

        if let run = containing {
            remove(run)
            if newCount > 0 {
                add(Run(start: run.start, end: run.end, days: run.days,
                        completed: run.completed + newCount - oldCount))
            } else if day == run.start, day == run.end {
                return
            } else if day == run.start, let start = nextDay(after: day) {
                add(Run(start: start, end: run.end, days: run.days - 1, completed: run.completed - oldCount))
            } else if day == run.end, let end = previousDay(before: day) {
                add(Run(start: run.start, end: end, days: run.days - 1, completed: run.completed - oldCount))
            } else if let end = previousDay(before: day), let start = nextDay(after: day) {
                // An edit inside an existing streak splits only that streak.
                if let left = makeRun(from: run.start, through: end, counts: counts),
                   let right = makeRun(from: start, through: run.end, counts: counts) {
                    add(left)
                    add(right)
                }
            }
            return
        }

        guard newCount > 0 else { return }
        let left = insertion > 0 && nextDay(after: runs[insertion - 1].end) == day ? runs[insertion - 1] : nil
        let right = insertion < runs.count && nextDay(after: day) == runs[insertion].start ? runs[insertion] : nil
        if let left { remove(left) }
        if let right { remove(right) }
        add(Run(
            start: left?.start ?? day, end: right?.end ?? day,
            days: (left?.days ?? 0) + 1 + (right?.days ?? 0),
            completed: (left?.completed ?? 0) + newCount + (right?.completed ?? 0)
        ))
    }

    // MARK: - Private

    private func nextDay(after day: Date) -> Date? {
        calendar.dateInterval(of: .day, for: day)?.end
    }

    private func previousDay(before day: Date) -> Date? {
        calendar.date(byAdding: .day, value: -1, to: day).map { calendar.startOfDay(for: $0) }
    }

    private func makeRun(from start: Date, through end: Date, counts: [Date: Int]) -> Run? {
        var day = start
        var days = 0
        var completed = 0
        while day <= end {
            days += 1
            completed += counts[day, default: 0]
            guard let next = nextDay(after: day), next > day else { return nil }
            day = next
        }
        return Run(start: start, end: end, days: days, completed: completed)
    }

    private func ranksBefore(_ lhs: Run, _ rhs: Run) -> Bool {
        lhs.days == rhs.days ? lhs.start < rhs.start : lhs.days > rhs.days
    }

    private func add(_ run: Run) {
        let position = Self.insertionIndex(in: runs) { $0.start < run.start }
        runs.insert(run, at: position)
        let rank = Self.insertionIndex(in: rankedRuns) { ranksBefore($0, run) }
        rankedRuns.insert(run, at: rank)
    }

    private func remove(_ run: Run) {
        let position = Self.insertionIndex(in: runs) { $0.start < run.start }
        runs.remove(at: position)
        let rank = Self.insertionIndex(in: rankedRuns) { ranksBefore($0, run) }
        rankedRuns.remove(at: rank)
    }

    private static func insertionIndex(in runs: [Run], while precedes: (Run) -> Bool) -> Int {
        var lower = 0
        var upper = runs.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if precedes(runs[middle]) { lower = middle + 1 } else { upper = middle }
        }
        return lower
    }
}
