import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - GamificationHistoryStoreTests

@Suite(.tags(.home))
@MainActor
struct GamificationHistoryStoreTests {
    @Test func mixedHistoricalEditsMatchFullRecalculation() throws {
        let calendar = try makeCalendar("Europe/Warsaw")
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 2, hour: 12)))
        let taskIDs = [UUID(), UUID(), UUID()]
        let schedule = try snapshot(now: now, calendar: calendar)
        let store = GamificationHistoryStore()
        var history: [CompletedTask] = []
        var loads = 0
        _ = try store.makeStats(schedule: schedule, now: now, calendar: calendar) {
            loads += 1
            return history
        }

        for step in 0 ..< 80 {
            let date = try #require(calendar.date(byAdding: .day, value: (step * 7) % 12 - 9, to: now))
            let task = taskIDs[step % taskIDs.count]
            if step % 4 == 2, !history.isEmpty {
                let position = (step * 3) % history.count
                let old = history.remove(at: position)
                store.apply(inserting: nil, deleting: old, updating: nil)
            } else if step % 4 == 3, let old = history.first {
                let edited = CompletedTask(id: old.id, taskId: task, taskName: "Edited", completedAt: date)
                history[0] = edited
                store.apply(inserting: nil, deleting: nil, updating: edited)
            } else {
                let item = CompletedTask(taskId: task, taskName: step.isMultiple(of: 3) ? nil : "Task \(step)",
                                         completedAt: date)
                history.append(item)
                store.apply(inserting: item, deleting: nil, updating: nil)
            }
            let actual = try store.makeStats(schedule: schedule, now: now, calendar: calendar) {
                loads += 1
                return history
            }
            let expected = GamificationService.makeStats(
                completions: history, schedule: schedule, now: now, calendar: calendar
            )
            compare(actual, expected)
        }
        #expect(loads == 1)
    }

    @Test func incrementalChangesMatchFullHistoryWithoutReloading() throws {
        let calendar = try makeCalendar("Europe/Warsaw")
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 2, hour: 12)))
        let firstTask = UUID()
        let secondTask = UUID()
        let roomID = UUID()
        func completion(_ offset: Int, task: UUID, name: String) throws -> CompletedTask {
            let date = try #require(calendar.date(byAdding: .day, value: offset, to: today))
            return CompletedTask(taskId: task, roomId: roomID, roomName: "Kitchen", taskName: name, completedAt: date)
        }

        let first = try completion(-4, task: firstTask, name: "Counters")
        let middle = try completion(-3, task: firstTask, name: "Counters")
        let next = try completion(-2, task: firstTask, name: "Counters")
        let recent = try completion(-1, task: secondTask, name: "Floor")
        let duplicateDay = try completion(-1, task: firstTask, name: "Counters")
        var history = [first, middle, next, recent, duplicateDay, try completion(1, task: secondTask, name: "Floor")]
        let store = GamificationHistoryStore()
        var loads = 0

        func verify(now: Date, calendar: Calendar) throws {
            let schedule = try snapshot(now: now, calendar: calendar)
            let actual = try store.makeStats(schedule: schedule, now: now, calendar: calendar) {
                loads += 1
                return history
            }
            let expected = GamificationService.makeStats(
                completions: history, schedule: schedule, now: now, calendar: calendar
            )
            compare(actual, expected)
        }

        try verify(now: today, calendar: calendar)

        store.apply(inserting: nil, deleting: middle, updating: nil)
        history.removeAll { $0.id == middle.id }
        try verify(now: today, calendar: calendar)

        store.apply(inserting: nil, deleting: recent, updating: nil)
        history.removeAll { $0.id == recent.id }
        try verify(now: today, calendar: calendar)

        let edited = CompletedTask(
            id: next.id, taskId: secondTask, taskName: "Floor",
            completedAt: try #require(calendar.date(byAdding: .day, value: -4, to: today))
        )
        store.apply(inserting: nil, deleting: nil, updating: edited)
        history.removeAll { $0.id == edited.id }
        history.append(edited)
        let added = try completion(0, task: secondTask, name: "Floor")
        store.apply(inserting: added, deleting: nil, updating: nil)
        history.append(added)
        try verify(now: today, calendar: calendar)

        try verify(now: #require(calendar.date(byAdding: .day, value: 1, to: today)), calendar: calendar)
        try verify(now: today, calendar: calendar)
        try verify(now: today, calendar: makeCalendar("America/New_York"))
        #expect(loads == 1)
    }

    @Test(arguments: [false, true])
    func successfulTransactionsUpdateTheIndexAndFailuresLeaveItUntouched(useSwiftData: Bool) throws {
        let calendar = try makeCalendar("Europe/Warsaw")
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 2, hour: 12)))
        let store = GamificationHistoryStore()
        let (repository, transactionRepository) = try makeRepositories(useSwiftData: useSwiftData)
        let manager = CompletedTaskManager(repository: repository, activityHistory: store)
        let transaction = CompletionTransactionManager(
            repository: transactionRepository, activityHistory: store
        )
        let schedule = try snapshot(now: now, calendar: calendar)
        var loads = 0
        func stats() throws -> GamificationStats {
            try store.makeStats(schedule: schedule, now: now, calendar: calendar) {
                loads += 1
                return try manager.fetchAll()
            }
        }

        _ = try stats()
        let completion = CompletedTask(taskId: UUID(), taskName: "Counters", completedAt: now)
        try transaction.apply(schedule: ScheduleMutation(), inserting: completion, deleting: nil)
        #expect(try stats().activityData[calendar.startOfDay(for: now)] == 1)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateCompletionHistory) {
            try transaction.apply(schedule: ScheduleMutation(), inserting: completion, deleting: nil)
        }
        #expect(try stats().activityData[calendar.startOfDay(for: now)] == 1)

        try transaction.apply(schedule: ScheduleMutation(), inserting: nil, deleting: completion)
        #expect(try stats().activityData[calendar.startOfDay(for: now)] == 0)
        #expect(loads == 1)

        try manager.save(completion)
        #expect(try stats().activityData[calendar.startOfDay(for: now)] == 1)
        #expect(loads == 2)
    }

    // MARK: - Private

    private func makeRepositories(useSwiftData: Bool) throws
        -> (any CompletedTaskRepository, any CompletionTransactionRepository) {
        if useSwiftData {
            let container = try ModelContainer(
                for: ScheduledTaskEntity.self, CompletedTaskEntity.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            return (SwiftDataCompletedTaskRepository(container: container),
                    SwiftDataCompletionTransactionRepository(container: container))
        }
        let completed = MockCompletedTaskRepository(items: [])
        return (completed, MockCompletionTransactionRepository(
            scheduledRepository: MockScheduledTaskRepository(), completedRepository: completed
        ))
    }

    private func makeCalendar(_ timeZone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: timeZone))
        return calendar
    }

    private func snapshot(now: Date, calendar: Calendar) throws -> ScheduleReadSnapshot {
        try ScheduleReadService.makeSnapshot(input: .init(
            today: now, calendar: calendar, rooms: [], tasks: [], occurrences: [], completions: []
        ))
    }

    private func compare(_ actual: GamificationStats, _ expected: GamificationStats) {
        #expect(actual.activityData == expected.activityData)
        #expect(actual.thisWeekCompletions == expected.thisWeekCompletions)
        #expect(actual.lastWeekCompletions == expected.lastWeekCompletions)
        #expect(actual.currentStreak == expected.currentStreak)
        #expect(actual.longestStreak == expected.longestStreak)
        #expect(actual.activeStreak?.dates == expected.activeStreak?.dates)
        #expect(actual.activeStreak?.completed == expected.activeStreak?.completed)
        #expect(actual.recordStreak?.dates == expected.recordStreak?.dates)
        #expect(actual.recordStreak?.completed == expected.recordStreak?.completed)
        #expect(actual.month.buckets.map(\.completed) == expected.month.buckets.map(\.completed))
        #expect(actual.month.activeDays == expected.month.activeDays)
        #expect(actual.year.buckets.map(\.completed) == expected.year.buckets.map(\.completed))
        #expect(actual.year.activeDays == expected.year.activeDays)
        #expect(actual.mostCompletedTasks.map(\.id) == expected.mostCompletedTasks.map(\.id))
        #expect(actual.mostCompletedTasks.map(\.name) == expected.mostCompletedTasks.map(\.name))
        #expect(actual.mostCompletedTasks.map(\.completed) == expected.mostCompletedTasks.map(\.completed))
        #expect(actual.mostCompletedTasks.map(\.lastCompletedAt) == expected.mostCompletedTasks.map(\.lastCompletedAt))
    }
}
