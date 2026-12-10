import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - SkipCoordinatorAtomicityTests

@Suite(.tags(.home, .critical))
@MainActor
struct SkipCoordinatorAtomicityTests {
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

        init(useSwiftData: Bool, failTransaction: Bool = false) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 24)))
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
                completionTransaction: stores.completionTransaction,
                skipTransaction: skipTransaction, calendar: calendar
            )
        }
    }
}
