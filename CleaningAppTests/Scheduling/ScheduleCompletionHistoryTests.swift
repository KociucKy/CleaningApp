import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - ScheduleCompletionHistoryTests

@Suite(.tags(.home, .critical))
@MainActor
struct ScheduleCompletionHistoryTests {
    @Test func completionPersistsRoomAndTaskSnapshotsAndCanBeDeleted() throws {
        let fixture = try Fixture()
        try fixture.coordinator.complete(
            scheduledTaskId: fixture.occurrence.id, completedAt: fixture.today, recordedAt: fixture.today
        )

        let history = try #require(fixture.completions.fetchAll().first)
        #expect(history.scheduledTaskId == fixture.occurrence.id)
        #expect(history.roomId == fixture.room.id)
        #expect(history.roomName == fixture.room.name)
        #expect(history.taskName == fixture.task.name)
        #expect(try fixture.completions.fetchAll(forRoomId: fixture.room.id).count == 1)

        try fixture.coordinator.deleteCompletion(history, deletedAt: fixture.today, dailyLimit: 30)
        #expect(try fixture.completions.fetchAll().isEmpty)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id)?.status == .planned)
    }

    @Test func deletingAnElapsedCompletionReconcilesItIntoTheCurrentPlan() throws {
        let fixture = try Fixture()
        try fixture.coordinator.complete(
            scheduledTaskId: fixture.occurrence.id, completedAt: fixture.today, recordedAt: fixture.today
        )
        let history = try #require(fixture.completions.fetchAll().first)
        let tomorrow = try #require(fixture.calendar.date(byAdding: .day, value: 1, to: fixture.today))

        try fixture.coordinator.deleteCompletion(history, deletedAt: tomorrow, dailyLimit: 30)

        let occurrences = try fixture.scheduled.fetchAll()
        #expect(try fixture.completions.fetchAll().isEmpty)
        #expect(occurrences.first(where: { $0.id == fixture.occurrence.id })?.status == .postponed)
        #expect(occurrences.contains { $0.sourceOccurrenceId == fixture.occurrence.id && $0.status == .planned })
    }

    @Test func missingTaskOrRoomDoesNotChangeTheOccurrence() throws {
        let fixture = try Fixture()
        fixture.taskRepository.items = []
        #expect(throws: CleaningScheduleCoordinatorError.roomTaskNotFound) {
            try fixture.coordinator.complete(
                scheduledTaskId: fixture.occurrence.id, completedAt: fixture.today, recordedAt: fixture.today
            )
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id)?.status == .planned)
        #expect(try fixture.completions.fetchAll().isEmpty)

        try fixture.tasks.save(fixture.task)
        fixture.roomRepository.items = []
        #expect(throws: CleaningScheduleCoordinatorError.roomNotFound) {
            try fixture.coordinator.complete(
                scheduledTaskId: fixture.occurrence.id, completedAt: fixture.today, recordedAt: fixture.today
            )
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id)?.status == .planned)
        #expect(try fixture.completions.fetchAll().isEmpty)
    }

    @Test func deletionWithMissingOccurrenceKeepsHistoryDeletable() throws {
        let fixture = try Fixture()
        let orphan = CompletedTask(taskId: fixture.task.id, roomId: fixture.room.id,
                                   scheduledTaskId: UUID(), completedAt: fixture.today)
        try fixture.completions.save(orphan)
        try fixture.coordinator.deleteCompletion(orphan, deletedAt: fixture.today, dailyLimit: 30)
        #expect(try fixture.completions.fetchAll().isEmpty)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id)?.status == .planned)
    }

    @Test func swiftDataTransactionRollsBackOnHistoryFailure() throws {
        let container = try ModelContainer(
            for: ScheduledTaskEntity.self, CompletedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let completions = CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container))
        var occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try scheduled.save(occurrence)
        let existing = CompletedTask(taskId: occurrence.taskId, completedAt: Date())
        try completions.save(existing)
        occurrence.status = .completed
        let transaction = SwiftDataCompletionTransactionRepository(container: container)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateCompletionHistory) {
            try transaction.apply(schedule: ScheduleMutation(occurrencesToUpdate: [occurrence]),
                                  inserting: existing, deleting: nil)
        }
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try completions.fetchAll().count == 1)
    }

    @Test func completionTransactionLeavesUnrelatedPendingChangesUntouched() throws {
        let container = try ModelContainer(
            for: ScheduledTaskEntity.self, CompletedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let history = CompletedTaskEntity(taskId: UUID(), taskName: "Original")
        context.insert(history)
        try context.save()
        history.taskName = "Unsaved change"
        let missing = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        let transaction = SwiftDataCompletionTransactionRepository(container: container)

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try transaction.apply(schedule: ScheduleMutation(occurrencesToUpdate: [missing]),
                                  inserting: nil, deleting: nil)
        }

        #expect(context.hasChanges)
        #expect(history.taskName == "Unsaved change")
        context.rollback()
    }

    @Test func swiftDataCompletionAppearsInRoomHistoryAndCanBeRestored() throws {
        let container = try ModelContainer(
            for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
            CompletedTaskEntity.self, SkippedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let roomRepository = SwiftDataRoomRepository(container: container)
        let rooms = RoomManager(repository: roomRepository)
        let tasks = RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                    roomRepository: roomRepository)
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let completions = CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container))
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: tasks,
            scheduledTaskManager: scheduled,
            completedTaskManager: completions,
            skippedTaskManager: SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container)),
            completionTransaction: CompletionTransactionManager(
                repository: SwiftDataCompletionTransactionRepository(container: container)
            ),
            skipTransaction: SkipTransactionManager(
                repository: SwiftDataSkipTransactionRepository(container: container)
            )
        )
        let today = Calendar.current.startOfDay(for: Date())
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily, estimatedDuration: .fifteenMinutes)
        try rooms.save(room)
        try tasks.save(task)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: today)
        try scheduled.save(occurrence)

        try coordinator.complete(scheduledTaskId: occurrence.id, completedAt: today, recordedAt: today)
        let service = CompletionHistoryReadService(roomTaskManager: tasks, completedTaskManager: completions)
        let history = try #require(service.fetch(forRoomID: room.id, limit: 50, offset: 0).first)
        #expect(history.taskName == task.name)
        #expect(history.roomName == room.name)
        try coordinator.deleteCompletion(history, deletedAt: today, dailyLimit: 30)
        #expect(try service.fetch(forRoomID: room.id, limit: 50, offset: 0).isEmpty)
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
    }

    @Test func swiftDataDeletionFailureRollsBackOccurrenceAndSuccessor() throws {
        let container = try ModelContainer(
            for: ScheduledTaskEntity.self, CompletedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        var occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date(), status: .completed)
        try scheduled.save(occurrence)
        let missingHistory = CompletedTask(taskId: occurrence.taskId, scheduledTaskId: occurrence.id)
        let successor = ScheduledTask(
            taskId: occurrence.taskId, scheduledDate: Date(), sourceOccurrenceId: occurrence.id
        )
        occurrence.status = .postponed

        #expect(throws: CleaningScheduleCoordinatorError.completedTaskHistoryNotFound) {
            try SwiftDataCompletionTransactionRepository(container: container).apply(
                schedule: ScheduleMutation(occurrencesToCreate: [successor], occurrencesToUpdate: [occurrence]),
                inserting: nil, deleting: missingHistory
            )
        }
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .completed)
        #expect(try scheduled.fetchSingle(for: successor.id) == nil)
    }

    @Test func swiftDataEditFailureRollsBackOccurrenceDate() throws {
        let container = try ModelContainer(
            for: ScheduledTaskEntity.self, CompletedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let originalDate = Date(timeIntervalSince1970: 1_000_000)
        let occurrence = ScheduledTask(taskId: UUID(), scheduledDate: originalDate, status: .completed)
        try scheduled.save(occurrence)
        let moved = ScheduledTask(
            id: occurrence.id, taskId: occurrence.taskId, scheduledDate: originalDate.addingTimeInterval(86_400),
            originalScheduledDate: occurrence.originalScheduledDate, status: .completed,
            createdAt: occurrence.createdAt, updatedAt: occurrence.updatedAt
        )
        let missingHistory = CompletedTask(taskId: occurrence.taskId, scheduledTaskId: occurrence.id)

        #expect(throws: CleaningScheduleCoordinatorError.completedTaskHistoryNotFound) {
            try SwiftDataCompletionTransactionRepository(container: container).apply(
                schedule: ScheduleMutation(occurrencesToUpdate: [moved]),
                inserting: nil, deleting: nil, updating: missingHistory
            )
        }
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.scheduledDate == originalDate)
    }

    @Test func legacyRoomQueryIncludesLinkedRecordsWithoutInventingSnapshots() throws {
        let container = try ModelContainer(
            for: CompletedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let manager = CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container))
        let roomID = UUID()
        let taskID = UUID()
        let date = Date()
        let legacy = CompletedTask(taskId: taskID, scheduledTaskId: UUID(), completedAt: date)
        let modern = CompletedTask(taskId: taskID, roomId: roomID, taskName: "Original", completedAt: date)
        let unlinked = CompletedTask(taskId: taskID, completedAt: date)
        let other = CompletedTask(taskId: UUID(), scheduledTaskId: UUID(), completedAt: date)
        for completion in [legacy, modern, unlinked, other] { try manager.save(completion) }

        let first = try manager.fetchAll(forRoomId: roomID, legacyTaskIDs: [taskID], limit: 1, offset: 0)
        let second = try manager.fetchAll(forRoomId: roomID, legacyTaskIDs: [taskID], limit: 1, offset: 1)
        #expect(Set((first + second).map(\.id)) == [legacy.id, modern.id])
        let recovered = try #require((first + second).first { $0.id == legacy.id })
        #expect(recovered.roomId == nil)
        #expect(recovered.taskName == nil)
        let noCurrentTasks = try manager.fetchAll(forRoomId: roomID, legacyTaskIDs: [], limit: 50, offset: 0)
        #expect(noCurrentTasks.map(\.id) == [modern.id])
    }

    @Test func activityLogResolvesLegacyTaskNameWithoutChangingTheStoredSnapshot() throws {
        let container = Dependencies(config: .mock).dependencyContainer
        let rooms = try #require(container.resolve(RoomManager.self))
        let tasks = try #require(container.resolve(RoomTaskManager.self))
        let completions = try #require(container.resolve(CompletedTaskManager.self))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Current name", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)
        try rooms.save(room)
        try tasks.save(task)
        let legacy = CompletedTask(taskId: task.id, scheduledTaskId: UUID())
        try completions.save(legacy)

        let entries = try CoreInteractor(container: container).fetchCompletedTasks(
            forRoomId: room.id, limit: 50, offset: 0
        )
        let entry = try #require(entries.first { $0.id == legacy.id })
        #expect(entry.currentTaskName == "Current name")
        #expect(entry.taskName == nil)
        #expect(try completions.fetchSingle(for: legacy.id)?.taskName == nil)
    }

    @MainActor
    private struct Fixture {
        let calendar: Calendar
        let today: Date
        let room: RoomEntity
        let roomRepository: MockRoomRepository
        let taskRepository: MockRoomTaskRepository
        let tasks: RoomTaskManager
        let task: RoomTask
        let occurrence: ScheduledTask
        let scheduled: ScheduledTaskManager
        let completions: CompletedTaskManager
        let coordinator: CleaningScheduleCoordinator

        init() throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)))
            let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
            let roomRepository = MockRoomRepository(items: [room])
            let taskRepository = MockRoomTaskRepository(items: [])
            let tasks = RoomTaskManager(taskRepository: taskRepository, roomRepository: roomRepository)
            let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                                estimatedDuration: .fifteenMinutes, createdAt: today)
            let occurrence = ScheduledTask(taskId: task.id, scheduledDate: today)
            let scheduledRepository = MockScheduledTaskRepository()
            let scheduled = ScheduledTaskManager(repository: scheduledRepository)
            let completedRepository = MockCompletedTaskRepository(items: [])
            let completions = CompletedTaskManager(repository: completedRepository)
            try tasks.save(task)
            try scheduled.save(occurrence)
            let coordinator = CleaningScheduleCoordinator(
                roomTaskManager: tasks, scheduledRepository: scheduledRepository, completedRepository: completedRepository,
                skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()), calendar: calendar
            )
            self.calendar = calendar
            self.today = today
            self.room = room
            self.roomRepository = roomRepository
            self.taskRepository = taskRepository
            self.tasks = tasks
            self.task = task
            self.occurrence = occurrence
            self.scheduled = scheduled
            self.completions = completions
            self.coordinator = coordinator
        }
    }
}
