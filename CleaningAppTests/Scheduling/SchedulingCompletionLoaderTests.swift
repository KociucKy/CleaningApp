import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - SchedulingCompletionLoaderTests

@Suite(.tags(.home, .critical))
@MainActor
struct SchedulingCompletionLoaderTests {
    @Test(arguments: [false, true])
    func usesInjectedRecurrenceRuleToSelectHistory(useSwiftData: Bool) throws {
        let calculator = StubRecurrenceRuleProvider()
        let fixture = try Fixture(useSwiftData: useSwiftData, recurrenceCalculator: calculator)
        let task = fixture.task(frequency: .daily)
        let oldCompletion = CompletedTask(taskId: task.id, completedAt: try fixture.date(9, 1))
        try fixture.completed.save(oldCompletion)

        let loaded = try fixture.loader.load(tasks: [task], occurrences: [], today: fixture.today,
                                             calendar: fixture.calendar)

        #expect(calculator.frequencies == [.daily])
        #expect(loaded.map(\.id) == [oldCompletion.id])
    }

    @Test(arguments: [false, true])
    func retainsMonthlyHistoryLatestIntervalCompletionAndLinkedPlanHistory(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let monthly = fixture.task(frequency: .timesPerMonth(2))
        let interval = fixture.task(frequency: .everyXDays(3))
        let weekly = fixture.task(frequency: .timesPerWeek(1))
        let oldMonthly = CompletedTask(taskId: monthly.id, completedAt: try fixture.date(9, 1))
        let futureMonthly = CompletedTask(taskId: monthly.id, completedAt: try fixture.date(11, 1))
        let oldInterval = CompletedTask(taskId: interval.id, completedAt: try fixture.date(9, 1))
        let latestInterval = CompletedTask(taskId: interval.id, completedAt: try fixture.date(10, 18))
        let recentInterval = CompletedTask(taskId: interval.id, completedAt: try fixture.date(10, 19))
        let irrelevantWeekly = CompletedTask(taskId: weekly.id, completedAt: try fixture.date(9, 1))
        let planned = ScheduledTask(taskId: weekly.id, scheduledDate: fixture.today)
        let linkedWeekly = CompletedTask(taskId: weekly.id, scheduledTaskId: planned.id,
                                         completedAt: try fixture.date(9, 2))
        for item in [oldMonthly, futureMonthly, oldInterval, latestInterval, recentInterval,
                     irrelevantWeekly, linkedWeekly] {
            try fixture.completed.save(item)
        }

        let loaded = try fixture.loader.load(tasks: [monthly, interval, weekly], occurrences: [planned],
                                             today: fixture.today, calendar: fixture.calendar)

        #expect(Set(loaded.map(\.id)) == [oldMonthly.id, futureMonthly.id, latestInterval.id,
                                         recentInterval.id, linkedWeekly.id])
    }

    @Test(arguments: [false, true])
    func duplicateHistoryRecordsRemainDistinct(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let task = fixture.task(frequency: .monthly)
        let duplicateID = UUID()
        try fixture.insertDuplicate(id: duplicateID, taskID: task.id, date: fixture.today)

        let loaded = try fixture.loader.load(tasks: [task], occurrences: [], today: fixture.today,
                                             calendar: fixture.calendar)

        #expect(loaded.filter { $0.id == duplicateID }.count == 2)
    }

    @Test(arguments: [false, true])
    func planningLoadsAllBatchesOnceDespiteRepeatedIDs(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let oldDate = try fixture.date(9, 1)
        let end = try #require(fixture.calendar.date(byAdding: .day, value: 7, to: fixture.today))
        let monthlyIDs = (0 ..< 205).map { _ in UUID() }
        let occurrenceIDs = (0 ..< 205).map { _ in UUID() }
        let monthlyHistory = monthlyIDs.enumerated().map { index, taskID in
            CompletedTaskEntity(taskId: taskID, completedAt: index == 0 ? fixture.today : oldDate)
        }
        let linkedHistory = occurrenceIDs.map {
            CompletedTaskEntity(taskId: UUID(), scheduledTaskId: $0, completedAt: oldDate)
        }
        try fixture.insert(monthlyHistory + linkedHistory)

        let loaded = try fixture.completed.fetchForPlanning(
            monthlyTaskIDs: monthlyIDs + monthlyIDs, intervalTaskIDs: [], from: fixture.today, until: end,
            plannedOccurrenceIDs: occurrenceIDs + occurrenceIDs
        )

        let expected = Set((monthlyHistory + linkedHistory).map(\.id))
        #expect(loaded.count == expected.count)
        #expect(Set(loaded.map(\.id)) == expected)
    }

    @Test(arguments: [false, true])
    func dailyTasksDoNotLoadUnrelatedPastCompletions(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let task = fixture.task(frequency: .daily)
        for day in 1 ... 100 {
            let date = try #require(fixture.calendar.date(byAdding: .day, value: -day, to: fixture.today))
            try fixture.completed.save(CompletedTask(taskId: task.id, completedAt: date))
        }
        let todayCompletion = CompletedTask(taskId: task.id, completedAt: fixture.today)
        try fixture.completed.save(todayCompletion)

        let loaded = try fixture.loader.load(tasks: [task], occurrences: [], today: fixture.today,
                                             calendar: fixture.calendar)

        #expect(loaded.map(\.id) == [todayCompletion.id])
    }

    @Test(arguments: [false, true])
    func excludingLatestCompletionRestoresEarlierIntervalAnchor(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let task = fixture.task(frequency: .everyXDays(3))
        let earlier = CompletedTask(taskId: task.id, completedAt: try fixture.date(10, 10))
        let removed = CompletedTask(taskId: task.id, completedAt: try fixture.date(10, 17))
        try fixture.completed.save(earlier)
        try fixture.completed.save(removed)

        let loaded = try fixture.loader.load(tasks: [task], occurrences: [], today: fixture.today,
                                             calendar: fixture.calendar, excludingCompletionIDs: [removed.id])

        #expect(loaded.map(\.id) == [earlier.id])
        let scheduler = SchedulingService()
        let fullInput = SchedulingInput(tasks: [task], scheduledTasks: [], completedTasks: [earlier],
                                        skippedTasks: [], today: fixture.today, dailyLimit: 30,
                                        calendar: fixture.calendar)
        let selectedInput = SchedulingInput(tasks: [task], scheduledTasks: [], completedTasks: loaded,
                                            skippedTasks: [], today: fixture.today, dailyLimit: 30,
                                            calendar: fixture.calendar)
        #expect(signature(scheduler.makeMutation(input: fullInput))
            == signature(scheduler.makeMutation(input: selectedInput)))
    }

    @Test(arguments: [false, true], [2, 65])
    func manyIntervalTasksKeepTheLatestEarlierCompletion(useSwiftData: Bool, recordsPerTask: Int) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let tasks = (0 ..< 32).map { _ in fixture.task(frequency: .everyXDays(3)) }
        var records: [CompletedTaskEntity] = []
        var expected = Set<UUID>()
        for task in tasks {
            for offset in 0 ..< recordsPerTask {
                let date = try #require(fixture.calendar.date(byAdding: .day, value: -30 - offset, to: fixture.today))
                let item = CompletedTaskEntity(taskId: task.id, completedAt: date)
                if offset == 0 { expected.insert(item.id) }
                records.append(item)
            }
        }
        try fixture.insert(records)

        let loaded = try fixture.loader.load(tasks: tasks, occurrences: [], today: fixture.today,
                                             calendar: fixture.calendar)

        #expect(Set(loaded.map(\.id)) == expected)
    }

    @Test(arguments: [false, true])
    func narrowedHistoryProducesTheSameRefreshAndReplan(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let daily = fixture.task(frequency: .daily)
        let weekly = fixture.task(frequency: .timesPerWeek(1))
        let dayInterval = fixture.task(frequency: .everyXDays(3))
        let monthInterval = fixture.task(frequency: .everyXMonths(3))
        let monthly = fixture.task(frequency: .timesPerMonth(2))
        let tasks = [daily, weekly, dayInterval, monthInterval, monthly]
        let planned = ScheduledTask(taskId: weekly.id, scheduledDate: fixture.today)
        let occurrences = [planned]
        let history = [
            CompletedTask(taskId: daily.id, completedAt: try fixture.date(9, 1)),
            CompletedTask(taskId: daily.id, completedAt: fixture.today),
            CompletedTask(taskId: weekly.id, scheduledTaskId: planned.id, completedAt: try fixture.date(9, 2)),
            CompletedTask(taskId: dayInterval.id, completedAt: try fixture.date(9, 3)),
            CompletedTask(taskId: dayInterval.id, completedAt: try fixture.date(10, 17)),
            CompletedTask(taskId: monthInterval.id, completedAt: try fixture.date(9, 4)),
            CompletedTask(taskId: monthly.id, completedAt: try fixture.date(9, 5))
        ]
        for item in history { try fixture.completed.save(item) }
        let selected = try fixture.loader.load(tasks: tasks, occurrences: occurrences, today: fixture.today,
                                               calendar: fixture.calendar)
        let fullInput = SchedulingInput(tasks: tasks, scheduledTasks: occurrences, completedTasks: history,
                                        skippedTasks: [], today: fixture.today, dailyLimit: 30,
                                        calendar: fixture.calendar)
        let selectedInput = SchedulingInput(tasks: tasks, scheduledTasks: occurrences, completedTasks: selected,
                                            skippedTasks: [], today: fixture.today, dailyLimit: 30,
                                            calendar: fixture.calendar)
        let scheduler = SchedulingService()

        #expect(signature(scheduler.makeMutation(input: fullInput))
            == signature(scheduler.makeMutation(input: selectedInput)))
        let fullReplan = scheduler.makeReplanMutation(input: fullInput)
        let selectedReplan = scheduler.makeReplanMutation(input: selectedInput)
        #expect(signature(fullReplan) == signature(selectedReplan))
        #expect(!selectedReplan.occurrencesToUpdate.contains { $0.id == planned.id })
    }

    private func signature(_ mutation: ScheduleMutation) -> [String] {
        let created = mutation.occurrencesToCreate.map {
            let source = $0.sourceOccurrenceId?.uuidString ?? "nil"
            return "create|\($0.taskId)|\($0.scheduledDate.timeIntervalSince1970)|\($0.status.rawValue)|\(source)"
        }
        let updated = mutation.occurrencesToUpdate.map {
            "update|\($0.id)|\($0.scheduledDate.timeIntervalSince1970)|\($0.status.rawValue)"
        }
        return (created + updated).sorted()
    }

    @MainActor
    private struct Fixture {
        let calendar: Calendar
        let today: Date
        let completed: CompletedTaskManager
        let loader: SchedulingCompletionLoader
        let mock: MockCompletedTaskRepository?
        let container: ModelContainer?

        init(useSwiftData: Bool,
             recurrenceCalculator: any SchedulingRecurrenceRuleProviding = SchedulingRecurrenceCalculator()) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            self.calendar = calendar
            today = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)))
            let repository: any CompletedTaskRepository
            if useSwiftData {
                let container = try ModelContainer(for: CompletedTaskEntity.self,
                                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                self.container = container
                mock = nil
                repository = SwiftDataCompletedTaskRepository(container: container)
            } else {
                let mock = MockCompletedTaskRepository(items: [])
                self.mock = mock
                container = nil
                repository = mock
            }
            let completed = CompletedTaskManager(repository: repository)
            self.completed = completed
            loader = SchedulingCompletionLoader(completed: completed, scheduler: SchedulingService(),
                                                recurrenceCalculator: recurrenceCalculator)
        }

        func task(frequency: Frequency) -> RoomTask {
            RoomTask(name: "Task", roomId: UUID(), frequency: frequency, estimatedDuration: .fifteenMinutes,
                     createdAt: today)
        }

        func date(_ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        }

        func insertDuplicate(id: UUID, taskID: UUID, date: Date) throws {
            let first = CompletedTaskEntity(id: id, taskId: taskID, completedAt: date)
            let second = CompletedTaskEntity(id: id, taskId: taskID, completedAt: date)
            try insert([first, second])
        }

        func insert(_ records: [CompletedTaskEntity]) throws {
            if let mock {
                mock.items.append(contentsOf: records)
            } else if let container {
                for record in records { container.mainContext.insert(record) }
                try container.mainContext.save()
            }
        }
    }

    @MainActor
    private final class StubRecurrenceRuleProvider: SchedulingRecurrenceRuleProviding {
        private(set) var frequencies: [Frequency] = []

        func rule(for frequency: Frequency) -> SchedulingFrequencyRule {
            frequencies.append(frequency)
            return .monthlyQuota(1)
        }
    }
}
