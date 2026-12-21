import Foundation
import Testing
import UserDefaultsKit
@testable import CleaningApp

// MARK: - CoreInteractorScheduleTests

@Suite(.tags(.home))
@MainActor
struct CoreInteractorScheduleTests {
    // MARK: - Tests

    @Test func saveRoomTask_refreshesSchedule() throws {
        let dependencies = Dependencies(config: .mock)
        let scheduledTaskManager = try #require(
            dependencies.dependencyContainer.resolve(ScheduledTaskManager.self)
        )
        let taskManager = try #require(dependencies.dependencyContainer.resolve(RoomTaskManager.self))
        for task in try taskManager.fetchAll() { try taskManager.delete(task) }
        let interactor = CoreInteractor(container: dependencies.dependencyContainer)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let roomTask = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes
        )
        try interactor.saveRoom(room)

        try interactor.saveRoomTask(roomTask)

        #expect(
            try scheduledTaskManager.fetchAll().contains { occurrence in
                occurrence.taskId == roomTask.id && occurrence.status == .planned
            }
        )
    }

    @Test func deleteRoomTask_removesItsScheduledOccurrences() throws {
        let dependencies = Dependencies(config: .mock)
        let scheduledTaskManager = try #require(
            dependencies.dependencyContainer.resolve(ScheduledTaskManager.self)
        )
        let interactor = CoreInteractor(container: dependencies.dependencyContainer)
        let roomTask = RoomTask(
            name: "Clean counters",
            roomId: UUID(),
            frequency: .daily,
            estimatedDuration: .fifteenMinutes
        )
        let occurrence = ScheduledTask(taskId: roomTask.id, scheduledDate: Date())
        try scheduledTaskManager.save(occurrence)

        try interactor.deleteRoomTask(roomTask)

        #expect(try scheduledTaskManager.fetchAll(for: roomTask.id).isEmpty)
    }

    @Test func deleteRoom_removesChildTasksAndTheirScheduledOccurrences() throws {
        let dependencies = Dependencies(config: .mock)
        let roomTaskManager = try #require(
            dependencies.dependencyContainer.resolve(RoomTaskManager.self)
        )
        let scheduledTaskManager = try #require(
            dependencies.dependencyContainer.resolve(ScheduledTaskManager.self)
        )
        let interactor = CoreInteractor(container: dependencies.dependencyContainer)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let roomTask = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes
        )
        try interactor.saveRoom(room)
        try roomTaskManager.save(roomTask)
        try scheduledTaskManager.save(
            ScheduledTask(taskId: roomTask.id, scheduledDate: Date())
        )

        try interactor.deleteRoom(room)

        #expect(try roomTaskManager.fetchAll(for: room.id).isEmpty)
        #expect(try scheduledTaskManager.fetchAll(for: roomTask.id).isEmpty)
    }

    @Test func updatingFrequencyReplansExistingAutomaticWork() throws {
        let container = Dependencies(config: .mock).dependencyContainer
        let rooms = try #require(container.resolve(RoomManager.self))
        let tasks = try #require(container.resolve(RoomTaskManager.self))
        let scheduled = try #require(container.resolve(ScheduledTaskManager.self))
        let room = Room(name: "Kitchen", kind: .kitchen)
        try rooms.save(room)
        let created = try #require(Calendar.current.date(byAdding: .day, value: -30, to: Date()))
        var task = RoomTask(name: "Task", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fiveMinutes, createdAt: created)
        try tasks.save(task)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: Calendar.current.startOfDay(for: Date()))
        try scheduled.save(occurrence)
        task.frequency = .timesPerWeek(1)

        try CoreInteractor(container: container).updateRoomTask(task)

        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .cancelled)
        #expect(try tasks.fetchAll().first(where: { $0.id == task.id })?.frequency == .timesPerWeek(1))
    }

    @Test func invalidTaskEditDoesNotChangeTheTaskOrSchedule() throws {
        let container = Dependencies(config: .mock).dependencyContainer
        let rooms = try #require(container.resolve(RoomManager.self))
        let tasks = try #require(container.resolve(RoomTaskManager.self))
        let scheduled = try #require(container.resolve(ScheduledTaskManager.self))
        let room = Room(name: "Kitchen", kind: .kitchen)
        try rooms.save(room)
        var task = RoomTask(name: "Task", roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
        try tasks.save(task)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: Calendar.current.startOfDay(for: Date()))
        try scheduled.save(occurrence)
        task.roomId = UUID()
        task.frequency = .timesPerWeek(1)

        #expect(throws: CleaningScheduleCoordinatorError.roomNotFound) {
            try CoreInteractor(container: container).updateRoomTask(task)
        }

        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try tasks.fetchAll().first(where: { $0.id == task.id })?.frequency == .daily)
    }

    @Test func failedLimitReplanDoesNotChangeStoredSetting() throws {
        let container = Dependencies(config: .mock).dependencyContainer
        let tasks = try #require(container.resolve(RoomTaskManager.self))
        let completed = try #require(container.resolve(CompletedTaskManager.self))
        let skipped = try #require(container.resolve(SkippedTaskManager.self))
        let scheduled = ScheduledTaskManager(repository: FailingScheduledRepository())
        let scheduledMock = MockScheduledTaskRepository()
        let completedMock = MockCompletedTaskRepository(items: [])
        let skippedMock = MockSkippedTaskRepository()
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completed,
            skippedTaskManager: skipped,
            completionTransaction: CompletionTransactionManager(repository: MockCompletionTransactionRepository(
                scheduledRepository: scheduledMock, completedRepository: completedMock
            )),
            skipTransaction: SkipTransactionManager(repository: MockSkipTransactionRepository(
                scheduledRepository: scheduledMock, skippedRepository: skippedMock
            ))
        )
        container.register(CleaningScheduleCoordinator.self, service: coordinator)
        container.register(DailyScheduleLimitService.self, service: DailyScheduleLimitService(
            coordinator: coordinator,
            transaction: LimitPlanTransactionManager(
                repository: MockLimitPlanTransactionRepository(scheduled: FailingScheduledRepository())
            ),
            store: MockUserDefaultsStore()
        ))
        let interactor = CoreInteractor(container: container)
        let before = try interactor.dailyScheduleLimit()
        let proposed = before == 30 ? 35 : 30

        #expect(throws: TestError.failed) {
            _ = try interactor.updateDailyScheduleLimit(proposed)
        }

        #expect(try interactor.dailyScheduleLimit() == before)
    }

    private enum TestError: Error { case failed }

    private final class FailingScheduledRepository: ScheduledTaskRepository {
        func fetchAll() throws -> [ScheduledTaskEntity] { [] }
        func fetchPlanned(before endDate: Date) throws -> [ScheduledTaskEntity] { [] }
        func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTaskEntity] { [] }
        func fetchAll(for taskId: UUID) throws -> [ScheduledTaskEntity] { [] }
        func fetchSingle(for id: UUID) throws -> ScheduledTaskEntity? { nil }
        func save(_ item: ScheduledTaskEntity) throws {}
        func update(_ item: ScheduledTaskEntity) throws {}
        func delete(_ item: ScheduledTaskEntity) throws {}
        func apply(updates: [ScheduledTaskEntity], insertions: [ScheduledTaskEntity]) throws {
            throw TestError.failed
        }
    }
}
