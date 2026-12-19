import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - SkipCoordinatorAtomicityTests

@Suite(.tags(.home, .critical))
@MainActor
struct SkipCoordinatorAtomicityTests {
    @Test(arguments: [(false, -1), (false, 0), (false, 1), (false, 4), (false, 8), (true, 4), (true, 8)])
    func skipCreatesSuccessorAfterActionAndScheduledDays(useSwiftData: Bool, daysAhead: Int) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let scheduledDay = try #require(fixture.calendar.date(byAdding: .day, value: daysAhead, to: fixture.today))
        let scheduledTime = try #require(fixture.calendar.date(byAdding: .hour, value: 18, to: scheduledDay))
        let skippedAt = try #require(fixture.calendar.date(byAdding: .hour, value: 12, to: fixture.today))
        let expected = try #require(fixture.calendar.date(
            byAdding: .day, value: max(daysAhead, 0) + 1, to: fixture.today
        ))
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: scheduledTime)
        try fixture.scheduled.save(occurrence)

        let mutation = try fixture.coordinator.skip(
            scheduledTaskId: occurrence.id, skippedAt: skippedAt, dailyLimit: 30
        )

        let successor = try #require(mutation.occurrencesToCreate.first)
        #expect(successor.status == .planned)
        #expect(successor.scheduledDate == expected)
        #expect(successor.sourceOccurrenceId == occurrence.id)
        #expect(successor.createdAt == skippedAt)
        #expect(successor.updatedAt == skippedAt)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .skipped)
        #expect(try fixture.skipped.fetchAll().first?.scheduledTaskId == occurrence.id)

        try fixture.coordinator.undoSkip(scheduledTaskId: occurrence.id, restoredAt: skippedAt)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.scheduledDate == scheduledTime)
        #expect(try fixture.scheduled.fetchSingle(for: successor.id)?.status == .cancelled)
        #expect(try fixture.skipped.fetchAll().isEmpty)
    }

    @Test(arguments: [false, true])
    func undoSkipRestoresTheMovedOccurrencesDayRatherThanTheChainOrigin(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        try fixture.scheduled.delete(fixture.original)
        let friday = try #require(fixture.calendar.date(byAdding: .day, value: 4, to: fixture.today))
        let origin = ScheduledTask(taskId: fixture.task.id, scheduledDate: fixture.today, status: .postponed)
        let moved = ScheduledTask(taskId: fixture.task.id, scheduledDate: friday,
                                  originalScheduledDate: fixture.today, sourceOccurrenceId: origin.id)
        try fixture.scheduled.save(origin)
        try fixture.scheduled.save(moved)

        _ = try fixture.coordinator.skip(scheduledTaskId: moved.id, skippedAt: fixture.today, dailyLimit: 30)
        try fixture.coordinator.undoSkip(scheduledTaskId: moved.id, restoredAt: fixture.today)

        let restored = try #require(try fixture.scheduled.fetchSingle(for: moved.id))
        #expect(restored.status == .planned)
        #expect(restored.scheduledDate == friday)
        #expect(restored.originalScheduledDate == fixture.today)
    }

    @Test(arguments: [false, true])
    func fullFutureHorizonDoesNotPullSuccessorBeforeEligibleDay(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        try fixture.scheduled.delete(fixture.original)
        let skippedDay = try #require(fixture.calendar.date(byAdding: .day, value: 4, to: fixture.today))
        let eligibleDay = try #require(fixture.calendar.date(byAdding: .day, value: 1, to: skippedDay))
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: skippedDay)
        try fixture.scheduled.save(occurrence)
        let blocker = RoomTask(name: "Blocker", roomId: fixture.room.id, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: fixture.today)
        try fixture.tasks.save(blocker)
        let blockers = try (0 ... 3).map { offset in
            ScheduledTask(taskId: blocker.id, scheduledDate: try #require(
                fixture.calendar.date(byAdding: .day, value: offset, to: eligibleDay)
            ))
        }
        for blockerOccurrence in blockers { try fixture.scheduled.save(blockerOccurrence) }

        let skip = try fixture.coordinator.skip(
            scheduledTaskId: occurrence.id, skippedAt: fixture.today, dailyLimit: 30
        )
        let backlog = try #require(skip.occurrencesToCreate.first)
        #expect(backlog.status == .postponed)
        #expect(backlog.scheduledDate == eligibleDay)
        #expect(backlog.createdAt == fixture.today)

        let monday = try #require(fixture.calendar.date(byAdding: .day, value: 2, to: fixture.today))
        let blocked = try fixture.coordinator.refresh(today: monday, dailyLimit: 30)
        #expect(!blocked.occurrencesToCreate.contains { $0.sourceOccurrenceId == backlog.id })

        try fixture.scheduled.delete(blockers[0])
        let available = try fixture.coordinator.refresh(today: monday, dailyLimit: 30)
        let successor = try #require(available.occurrencesToCreate.first { $0.sourceOccurrenceId == backlog.id })
        #expect(successor.scheduledDate == eligibleDay)
        #expect(try fixture.scheduled.fetchSingle(for: backlog.id)?.status == .postponed)
        let refreshed = try fixture.coordinator.refresh(today: monday, dailyLimit: 30)
        #expect(!refreshed.occurrencesToCreate.contains { $0.sourceOccurrenceId == backlog.id })
    }

    @Test func futureSkipUsesCalendarDaysAcrossDaylightSavingTime() throws {
        let timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let fixture = try Fixture(useSwiftData: false, timeZone: timeZone,
                                  todayComponents: DateComponents(year: 2026, month: 3, day: 28))
        let sunday = try #require(fixture.calendar.date(byAdding: .day, value: 1, to: fixture.today))
        let monday = try #require(fixture.calendar.date(byAdding: .day, value: 1, to: sunday))
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: sunday)
        try fixture.scheduled.save(occurrence)

        let mutation = try fixture.coordinator.skip(
            scheduledTaskId: occurrence.id, skippedAt: fixture.today, dailyLimit: 30
        )

        #expect(mutation.occurrencesToCreate.first?.scheduledDate == monday)
    }

    @Test func urgentBacklogWaitsUntilItsEligibleDay() throws {
        let fixture = try Fixture(useSwiftData: false)
        let tomorrow = try #require(fixture.calendar.date(byAdding: .day, value: 1, to: fixture.today))
        let deferred = ScheduledTask(taskId: fixture.task.id, scheduledDate: tomorrow, status: .postponed)
        let analysis = SchedulingOccurrenceAnalysis(
            preservedOccurrences: [], overdueOccurrences: [], backlogOccurrences: [deferred]
        )
        let horizon = SchedulingService().makeHorizon(today: fixture.today, calendar: fixture.calendar)

        let candidates = SchedulingCandidateGenerator().makeUrgentCandidates(
            tasks: [fixture.task], analysis: analysis, horizon: horizon, calendar: fixture.calendar
        )

        #expect(candidates.count == 1)
        #expect(candidates.first?.earliestDate == tomorrow)
    }

    @Test func futureBacklogDoesNotHideReadyWorkForSameTask() throws {
        let fixture = try Fixture(useSwiftData: false)
        let nextMonday = try #require(fixture.calendar.date(byAdding: .day, value: 2, to: fixture.today))
        let yesterday = try #require(fixture.calendar.date(byAdding: .day, value: -1, to: fixture.today))
        let originalDate = try #require(fixture.calendar.date(byAdding: .day, value: -10, to: fixture.today))
        let future = ScheduledTask(taskId: fixture.task.id, scheduledDate: nextMonday,
                                   originalScheduledDate: originalDate, status: .postponed)
        let ready = ScheduledTask(taskId: fixture.task.id, scheduledDate: yesterday, status: .postponed)
        let analysis = SchedulingOccurrenceAnalysis(
            preservedOccurrences: [], overdueOccurrences: [], backlogOccurrences: [future, ready]
        )
        let horizon = SchedulingService().makeHorizon(today: fixture.today, calendar: fixture.calendar)

        let candidates = SchedulingCandidateGenerator().makeUrgentCandidates(
            tasks: [fixture.task], analysis: analysis, horizon: horizon, calendar: fixture.calendar
        )

        #expect(candidates.count == 1)
        #expect(candidates.first?.sourceOccurrenceId == ready.id)
    }

    @Test(arguments: [false, true])
    func skipWithNoCapacityAndUndoRemainConsistent(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let tomorrow = try #require(fixture.calendar.date(byAdding: .day, value: 1, to: fixture.today))
        let blocker = RoomTask(name: "Blocker", roomId: fixture.room.id, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: fixture.today)
        try fixture.tasks.save(blocker)
        try fixture.scheduled.save(ScheduledTask(taskId: blocker.id, scheduledDate: tomorrow))

        let mutation = try fixture.coordinator.skip(
            scheduledTaskId: fixture.original.id, skippedAt: fixture.today, dailyLimit: 30
        )

        let successor = try #require(mutation.occurrencesToCreate.first)
        #expect(successor.status == .postponed)
        #expect(successor.sourceOccurrenceId == fixture.original.id)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .skipped)
        #expect(try fixture.skipped.fetchAll().first?.scheduledTaskId == fixture.original.id)

        try fixture.coordinator.undoSkip(scheduledTaskId: fixture.original.id, restoredAt: fixture.today)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSingle(for: successor.id)?.status == .cancelled)
        #expect(try fixture.skipped.fetchAll().isEmpty)

        let retried = try fixture.coordinator.skip(
            scheduledTaskId: fixture.original.id, skippedAt: fixture.today, dailyLimit: 30
        )
        #expect(retried.occurrencesToCreate.first?.status == .postponed)
        #expect(try fixture.scheduled.fetchSingle(for: successor.id)?.status == .cancelled)
        #expect(try fixture.skipped.fetchAll().count == 1)
    }

    @Test func staleSkipHistoryPreventsSkipWithoutModifyingData() throws {
        let fixture = try Fixture(useSwiftData: false)
        let stale = SkippedTask(taskId: fixture.task.id, scheduledTaskId: fixture.original.id,
                                originalDate: fixture.today)
        try fixture.skipped.save(stale)

        #expect(throws: CleaningScheduleCoordinatorError.inconsistentSkipHistory) {
            try fixture.coordinator.skip(scheduledTaskId: fixture.original.id, skippedAt: fixture.today, dailyLimit: 30)
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.skipped.fetchAll().map(\.id) == [stale.id])
    }

    @Test func duplicateSkipHistoryPreventsUndoWithoutModifyingData() throws {
        let fixture = try Fixture(useSwiftData: false)
        _ = try fixture.coordinator.skip(scheduledTaskId: fixture.original.id, skippedAt: fixture.today, dailyLimit: 30)
        let duplicate = SkippedTask(taskId: fixture.task.id, scheduledTaskId: fixture.original.id,
                                    originalDate: fixture.today)
        try fixture.skipped.save(duplicate)
        let before = try fixture.scheduled.fetchAll()

        #expect(throws: CleaningScheduleCoordinatorError.inconsistentSkipHistory) {
            try fixture.coordinator.undoSkip(scheduledTaskId: fixture.original.id, restoredAt: fixture.today)
        }
        #expect(try fixture.scheduled.fetchAll() == before)
        #expect(try fixture.skipped.fetchAll().count == 2)
    }

    @Test func failedTransactionLeavesCoordinatorStateUnchanged() throws {
        let fixture = try Fixture(useSwiftData: false, failTransaction: true)
        #expect(throws: TestError.failed) {
            try fixture.coordinator.skip(scheduledTaskId: fixture.original.id, skippedAt: fixture.today, dailyLimit: 30)
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchAll().count == 1)
        #expect(try fixture.skipped.fetchAll().isEmpty)
    }

    private enum TestError: Error { case failed }

    private struct FailingTransaction: SkipTransactionRepository {
        func apply(schedule: ScheduleMutation, history: SkipHistoryChange) throws { throw TestError.failed }
    }

    @MainActor
    private struct Stores {
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completed: CompletedTaskManager
        let skipped: SkippedTaskManager
        let completionTransaction: any CompletionTransactionRepository
        let skipTransaction: any SkipTransactionRepository

        static func swiftData(room: Room) throws -> Stores {
            let container = try ModelContainer(
                for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
                CompletedTaskEntity.self, SkippedTaskEntity.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            let roomRepository = SwiftDataRoomRepository(container: container)
            try RoomManager(repository: roomRepository).save(room)
            return Stores(
                tasks: RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                       roomRepository: roomRepository),
                scheduled: ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container)),
                completed: CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container)),
                skipped: SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container)),
                completionTransaction: SwiftDataCompletionTransactionRepository(container: container),
                skipTransaction: SwiftDataSkipTransactionRepository(container: container)
            )
        }

        static func mock(room: Room) throws -> Stores {
            let roomRepository = MockRoomRepository(items: [])
            try RoomManager(repository: roomRepository).save(room)
            let scheduledRepository = MockScheduledTaskRepository()
            let completedRepository = MockCompletedTaskRepository(items: [])
            let skippedRepository = MockSkippedTaskRepository()
            skippedRepository.items = []
            return Stores(
                tasks: RoomTaskManager(
                    taskRepository: MockRoomTaskRepository(items: []), roomRepository: roomRepository
                ),
                scheduled: ScheduledTaskManager(repository: scheduledRepository),
                completed: CompletedTaskManager(repository: completedRepository),
                skipped: SkippedTaskManager(repository: skippedRepository),
                completionTransaction: MockCompletionTransactionRepository(
                    scheduledRepository: scheduledRepository, completedRepository: completedRepository
                ),
                skipTransaction: MockSkipTransactionRepository(
                    scheduledRepository: scheduledRepository, skippedRepository: skippedRepository
                )
            )
        }
    }

    @MainActor
    private struct Fixture {
        let calendar: Calendar
        let today: Date
        let room: Room
        let task: RoomTask
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let skipped: SkippedTaskManager
        let original: ScheduledTask
        let coordinator: CleaningScheduleCoordinator

        init(
            useSwiftData: Bool,
            failTransaction: Bool = false,
            timeZone: TimeZone = TimeZone(secondsFromGMT: 0) ?? .current,
            todayComponents: DateComponents = DateComponents(year: 2026, month: 10, day: 24)
        ) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let today = try #require(calendar.date(from: todayComponents))
            let room = Room(name: "Kitchen", kind: .kitchen)
            let task = RoomTask(name: "Counters", roomId: room.id, frequency: .weekly,
                                estimatedDuration: .fifteenMinutes, createdAt: today)
            let stores = try useSwiftData ? Stores.swiftData(room: room) : Stores.mock(room: room)
            let skipTransaction: any SkipTransactionRepository = failTransaction
                ? FailingTransaction() : stores.skipTransaction
            try stores.tasks.save(task)
            let original = ScheduledTask(taskId: task.id, scheduledDate: today)
            try stores.scheduled.save(original)
            self.calendar = calendar
            self.today = today
            self.room = room
            self.task = task
            tasks = stores.tasks
            scheduled = stores.scheduled
            skipped = stores.skipped
            self.original = original
            coordinator = CleaningScheduleCoordinator(
                roomTaskManager: stores.tasks, scheduledTaskManager: stores.scheduled,
                completedTaskManager: stores.completed, skippedTaskManager: stores.skipped,
                completionTransaction: CompletionTransactionManager(repository: stores.completionTransaction),
                skipTransaction: SkipTransactionManager(repository: skipTransaction), calendar: calendar
            )
        }
    }
}
