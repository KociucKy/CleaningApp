import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - MonthlyRecoveryTests

@Suite(.tags(.home, .critical))
@MainActor
struct MonthlyRecoveryTests {
    private let scheduler = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func recoveryUsesInjectedFulfillmentCalculator() throws {
        let calculator = StubMonthlyFulfillmentCalculator()
        let service = SchedulingService(
            monthlyRecoveryPlanner: SchedulingMonthlyRecoveryPlanner(monthlyPlanner: calculator)
        )
        let task = try makeTask(created: date(2026, 1, 1))
        let today = try date(2026, 2, 9)

        let mutation = service.makeMutation(input: input(task: task, today: today))

        #expect(calculator.taskIDs == [task.id])
        #expect(calculator.starts == [try date(2026, 1, 1)])
        #expect(calculator.ends == [try date(2026, 1, 31)])
        #expect(calculator.includesHistoricalChains == [true])
        #expect(!mutation.occurrencesToCreate.contains { $0.status == .postponed })
    }

    @Test func missedMonthIsRecoveredAndAllocatedInTheCurrentWeek() throws {
        let task = try makeTask(created: date(2026, 10, 1))
        let today = try date(2026, 11, 9)

        let mutation = scheduler.makeMutation(input: input(task: task, today: today))

        let backlog = try #require(mutation.occurrencesToCreate.first { $0.status == .postponed })
        let successor = try #require(mutation.occurrencesToCreate.first { $0.sourceOccurrenceId == backlog.id })
        #expect(backlog.originalScheduledDate == (try date(2026, 10, 31)))
        #expect(backlog.scheduledDate == (try date(2026, 11, 1)))
        #expect(successor.status == .planned)
        #expect(successor.scheduledDate >= today)
    }

    @Test func eachMissedMonthIsRecoveredWithoutDuplicatingBacklogMarkers() throws {
        let task = try makeTask(created: date(2026, 1, 1))
        let today = try date(2026, 4, 6)
        let first = scheduler.makeMutation(input: input(task: task, today: today))
        let recovered = first.occurrencesToCreate.filter { $0.status == .postponed }

        #expect(Set(recovered.map(\.originalScheduledDate)) == [
            try date(2026, 1, 31), try date(2026, 2, 28), try date(2026, 3, 31)
        ])
        #expect(first.occurrencesToCreate.filter { $0.status == .planned }.count == 3)
        let secondInput = input(task: task, today: today, scheduled: first.occurrencesToCreate)
        let second = scheduler.makeMutation(input: secondInput)
        #expect(second == ScheduleMutation())
    }

    @Test func manyMissedMonthsRemainStableWhenOnlyOneWeekCanBeScheduled() throws {
        let task = try makeTask(created: date(2025, 1, 1))
        let today = try date(2026, 4, 6)
        let first = scheduler.makeMutation(input: input(task: task, today: today))

        #expect(first.occurrencesToCreate.filter { $0.status == .postponed }.count == 15)
        #expect(first.occurrencesToCreate.filter { $0.status == .planned }.count == 7)
        let next = scheduler.makeMutation(input: input(task: task, today: today, scheduled: first.occurrencesToCreate))
        #expect(next == ScheduleMutation())
    }

    @Test func completedCarryAlsoFulfillsTheMonthItWasCompleted() throws {
        let task = try makeTask(created: date(2026, 1, 1))
        let root = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 2, 1),
                                 originalScheduledDate: try date(2026, 1, 31), status: .postponed)
        let completed = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 2, 10),
                                      originalScheduledDate: root.originalScheduledDate, status: .completed,
                                      sourceOccurrenceId: root.id)
        let history = CompletedTask(taskId: task.id, scheduledTaskId: completed.id,
                                    completedAt: completed.scheduledDate)

        let mutation = scheduler.makeMutation(input: input(task: task, today: try date(2026, 3, 9),
                                                            scheduled: [root, completed], completed: [history]))

        #expect(!mutation.occurrencesToCreate.contains { $0.status == .postponed })
    }

    @Test func unfinishedCarryDoesNotFulfillAnotherMissedMonth() throws {
        let task = try makeTask(created: date(2026, 1, 1))
        let january = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 2, 1),
                                    originalScheduledDate: try date(2026, 1, 31), status: .postponed)
        let moved = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 5, 1),
                                  originalScheduledDate: january.originalScheduledDate,
                                  sourceOccurrenceId: january.id)

        let mutation = scheduler.makeMutation(input: input(task: task, today: try date(2026, 4, 6),
                                                            scheduled: [january, moved]))
        let dates = Set(mutation.occurrencesToCreate.filter { $0.status == .postponed }.map(\.originalScheduledDate))

        #expect(dates == [try date(2026, 2, 28), try date(2026, 3, 31)])
    }

    @Test func existingReservationCanFulfillRecoveredWorkWithoutDuplicatePlanning() throws {
        let task = try makeTask(created: date(2026, 10, 1))
        let today = try date(2026, 11, 9)
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 11, 12))

        let first = scheduler.makeMutation(input: input(task: task, today: today, scheduled: [reservation]))

        let backlog = try #require(first.occurrencesToCreate.first { $0.status == .postponed })
        let linked = try #require(first.occurrencesToUpdate.first { $0.id == reservation.id })
        #expect(linked.sourceOccurrenceId == backlog.id)
        #expect(!first.occurrencesToCreate.contains { $0.status == .planned })

        let next = scheduler.makeMutation(input: input(task: task, today: today, scheduled: [backlog, linked]))
        #expect(next == ScheduleMutation())
    }

    @Test func historicalRescheduleChainDoesNotRecreateAlreadyHandledWork() throws {
        let task = try makeTask(created: date(2026, 1, 1))
        let original = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 1, 20), status: .postponed)
        let moved = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 2, 10),
                                  originalScheduledDate: original.originalScheduledDate, status: .postponed,
                                  sourceOccurrenceId: original.id)
        let completed = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 3, 10),
                                      originalScheduledDate: original.originalScheduledDate, status: .completed,
                                      sourceOccurrenceId: moved.id)
        let history = CompletedTask(taskId: task.id, scheduledTaskId: completed.id,
                                    completedAt: completed.scheduledDate)

        let recoveryInput = input(task: task, today: try date(2026, 4, 6),
                                  scheduled: [original, moved, completed], completed: [history])
        let mutation = scheduler.makeMutation(input: recoveryInput)

        #expect(mutation.occurrencesToCreate.filter { $0.status == .postponed }.map(\.originalScheduledDate)
            == [try date(2026, 2, 28)])
    }

    @Test func earlyCompletionDoesNotFulfillTheFutureMonth() throws {
        let task = try makeTask(created: date(2026, 2, 1))
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 3, 1), status: .completed)
        let history = CompletedTask(taskId: task.id, scheduledTaskId: occurrence.id,
                                    completedAt: try date(2026, 2, 20))

        let mutation = scheduler.makeMutation(input: input(task: task, today: try date(2026, 4, 6),
                                                            scheduled: [occurrence], completed: [history]))

        #expect(mutation.occurrencesToCreate.filter { $0.status == .postponed }.map(\.originalScheduledDate)
            == [try date(2026, 3, 31)])
    }

    @Test func creationMonthIsProratedIncludingLeapDay() throws {
        let task = RoomTask(name: "Monthly", roomId: UUID(), frequency: .timesPerMonth(4),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2024, 2, 15))

        let mutation = scheduler.makeMutation(input: input(task: task, today: try date(2024, 3, 4)))
        let recovered = mutation.occurrencesToCreate.filter { $0.status == .postponed }
        let februaryEnd = try date(2024, 2, 29)

        #expect(recovered.count == 2)
        #expect(recovered.allSatisfy { $0.originalScheduledDate == februaryEnd })
    }

    @Test func historicalRecoveryUsesTheCurrentFrequencyAsTheEstimate() throws {
        let task = RoomTask(name: "Monthly", roomId: UUID(), frequency: .timesPerMonth(2),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 1, 1))
        let januaryCompletion = CompletedTask(taskId: task.id, completedAt: try date(2026, 1, 15))
        let recoveryInput = input(task: task, today: try date(2026, 3, 9), completed: [januaryCompletion])

        let mutation = scheduler.makeMutation(input: recoveryInput)
        let recovered = mutation.occurrencesToCreate.filter { $0.status == .postponed }
        let januaryEnd = try date(2026, 1, 31)
        let februaryEnd = try date(2026, 2, 28)

        #expect(recovered.filter { $0.originalScheduledDate == januaryEnd }.count == 1)
        #expect(recovered.filter { $0.originalScheduledDate == februaryEnd }.count == 2)
    }

    @Test func corruptChainsDoNotCreateRecoveryWork() throws {
        let task = try makeTask(created: date(2026, 1, 1))
        let firstID = UUID()
        let secondID = UUID()
        let first = ScheduledTask(id: firstID, taskId: task.id, scheduledDate: try date(2026, 1, 10),
                                  status: .postponed, sourceOccurrenceId: secondID)
        let second = ScheduledTask(id: secondID, taskId: task.id, scheduledDate: try date(2026, 1, 11),
                                   status: .postponed, sourceOccurrenceId: firstID)

        let mutation = scheduler.makeMutation(input: input(task: task, today: try date(2026, 4, 6),
                                                            scheduled: [first, second]))

        #expect(mutation == ScheduleMutation())
    }

    @Test func indexedRecoveryMatchesFullHistoryForMixedMultiMonthChains() throws {
        let start = try date(2023, 1, 1)
        let today = try date(2026, 1, 5)
        let task = RoomTask(name: "Monthly", roomId: UUID(), frequency: .timesPerMonth(3),
                            estimatedDuration: .fifteenMinutes, createdAt: start)
        var occurrences: [ScheduledTask] = []
        var completions: [CompletedTask] = []
        for offset in 0 ..< 36 {
            let month = try #require(calendar.date(byAdding: .month, value: offset, to: start))
            let later = try #require(calendar.date(byAdding: .month, value: 2, to: month))
            let root = ScheduledTask(taskId: task.id, scheduledDate: month, status: .postponed)
            let child = ScheduledTask(taskId: task.id, scheduledDate: later, originalScheduledDate: month,
                                      status: offset.isMultiple(of: 2) ? .completed : .planned,
                                      sourceOccurrenceId: root.id)
            occurrences += [root, child]
            if offset.isMultiple(of: 2) {
                completions.append(CompletedTask(taskId: task.id, scheduledTaskId: child.id, completedAt: later))
            }
            if offset.isMultiple(of: 3) {
                completions.append(CompletedTask(taskId: task.id, completedAt: month))
            }
        }
        let recoveryInput = input(task: task, today: today, scheduled: occurrences, completed: completions)
        let horizon = scheduler.makeHorizon(today: today, calendar: calendar)
        let analysis = SchedulingOccurrenceAnalyzer().analyze(scheduledTasks: occurrences, horizon: horizon,
                                                               calendar: calendar)
        let calculator = SchedulingRecurrenceCalculator()
        let actual = SchedulingMonthlyRecoveryPlanner(monthlyPlanner: SchedulingMonthlyQuotaPlanner()).makeBacklogs(
            input: recoveryInput, analysis: analysis, recurrenceCalculator: calculator
        )
        let planner = SchedulingMonthlyQuotaPlanner()
        var expected: [Date: Int] = [:]
        for offset in 0 ..< 36 {
            let month = try #require(calendar.date(byAdding: .month, value: offset, to: start))
            let nextMonth = try #require(calendar.date(byAdding: .month, value: 1, to: month))
            let lastDay = try #require(calendar.date(byAdding: .day, value: -1, to: nextMonth))
            let context = SchedulingMonthlyQuotaContext(
                input: recoveryInput, horizon: SchedulingHorizon(startDate: lastDay, endDate: lastDay, days: [lastDay]),
                preservedOccurrences: occurrences.filter { $0.status == .planned },
                backlogOccurrences: analysis.backlogOccurrences,
                deferredSources: recoveryInput.deferredSources(after: lastDay),
                urgentCandidates: [], urgentAllocations: [], recurrenceCalculator: calculator
            )
            expected[lastDay] = max(0, 3 - planner.fulfillmentCount(
                for: task.id, from: month, through: lastDay, context: context, includeHistoricalChains: true
            ))
        }
        let actualCounts = Dictionary(grouping: actual, by: \.originalScheduledDate).mapValues(\.count)
        #expect(expected.allSatisfy { actualCounts[$0.key, default: 0] == $0.value })
    }

    @Test(arguments: [false, true])
    func openingWithAnotherCurrentPlanStillRecoversMissedMonths(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData, calendar: calendar)
        let today = try date(2026, 4, 6)
        let task = try makeTask(created: date(2026, 1, 1))
        var savedTask = task
        savedTask.roomId = fixture.room.id
        let blocker = RoomTask(name: "Other", roomId: fixture.room.id, frequency: .daily,
                               estimatedDuration: .fiveMinutes, createdAt: today)
        try fixture.tasks.save(savedTask)
        try fixture.tasks.save(blocker)
        try fixture.scheduled.save(ScheduledTask(taskId: blocker.id, scheduledDate: today))

        try fixture.coordinator.ensureCurrent(today: today, dailyLimit: 30)
        let first = try fixture.scheduled.fetchAll()
        let recovered = first.filter { $0.taskId == savedTask.id && $0.status == .postponed }
        #expect(recovered.count == 3)

        try fixture.coordinator.ensureCurrent(today: today, dailyLimit: 30)
        #expect(Set(try fixture.scheduled.fetchAll().map(\.id)) == Set(first.map(\.id)))
    }

    private func makeTask(created: Date) -> RoomTask {
        RoomTask(name: "Monthly", roomId: UUID(), frequency: .monthly,
                 estimatedDuration: .fifteenMinutes, createdAt: created)
    }

    private func input(task: RoomTask, today: Date, scheduled: [ScheduledTask] = [],
                       completed: [CompletedTask] = []) -> SchedulingInput {
        SchedulingInput(tasks: [task], scheduledTasks: scheduled, completedTasks: completed, skippedTasks: [],
                        today: today, dailyLimit: 30, calendar: calendar)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    @MainActor
    private final class StubMonthlyFulfillmentCalculator: MonthlyQuotaFulfillmentCalculating {
        private(set) var taskIDs: [UUID] = []
        private(set) var starts: [Date] = []
        private(set) var ends: [Date] = []
        private(set) var includesHistoricalChains: [Bool] = []

        func fulfillmentCount(for taskID: UUID, from start: Date, through end: Date,
                              context: SchedulingMonthlyQuotaContext, includeHistoricalChains: Bool) -> Int {
            taskIDs.append(taskID)
            starts.append(start)
            ends.append(end)
            includesHistoricalChains.append(includeHistoricalChains)
            return 1
        }
    }

    @MainActor
    private struct Fixture {
        let room: Room
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let coordinator: CleaningScheduleCoordinator

        init(useSwiftData: Bool, calendar: Calendar) throws {
            let rooms: any RoomRepository
            let taskRepository: any RoomTaskRepository
            let scheduledRepository: any ScheduledTaskRepository
            let completed: CompletedTaskManager
            let skipped: SkippedTaskManager
            let completionTransaction: any CompletionTransactionRepository
            let skipTransaction: any SkipTransactionRepository
            if useSwiftData {
                let container = try ModelContainer(
                    for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
                    CompletedTaskEntity.self, SkippedTaskEntity.self,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true)
                )
                rooms = SwiftDataRoomRepository(container: container)
                taskRepository = SwiftDataRoomTaskRepository(container: container)
                scheduledRepository = SwiftDataScheduledTaskRepository(container: container)
                completed = CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container))
                skipped = SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container))
                completionTransaction = SwiftDataCompletionTransactionRepository(container: container)
                skipTransaction = SwiftDataSkipTransactionRepository(container: container)
            } else {
                let mockRooms = MockRoomRepository(items: [])
                let mockTasks = MockRoomTaskRepository(items: [])
                let mockScheduled = MockScheduledTaskRepository()
                let mockCompleted = MockCompletedTaskRepository(items: [])
                let mockSkipped = MockSkippedTaskRepository()
                rooms = mockRooms
                taskRepository = mockTasks
                scheduledRepository = mockScheduled
                completed = CompletedTaskManager(repository: mockCompleted)
                skipped = SkippedTaskManager(repository: mockSkipped)
                completionTransaction = MockCompletionTransactionRepository(
                    scheduledRepository: mockScheduled, completedRepository: mockCompleted
                )
                skipTransaction = MockSkipTransactionRepository(
                    scheduledRepository: mockScheduled, skippedRepository: mockSkipped
                )
            }
            let roomManager = RoomManager(repository: rooms)
            tasks = RoomTaskManager(taskRepository: taskRepository, roomRepository: rooms)
            scheduled = ScheduledTaskManager(repository: scheduledRepository)
            room = Room(name: "Kitchen", kind: .kitchen)
            try roomManager.save(room)
            coordinator = CleaningScheduleCoordinator(
                roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completed,
                skippedTaskManager: skipped,
                completionTransaction: CompletionTransactionManager(repository: completionTransaction),
                skipTransaction: SkipTransactionManager(repository: skipTransaction), calendar: calendar
            )
        }
    }
}
