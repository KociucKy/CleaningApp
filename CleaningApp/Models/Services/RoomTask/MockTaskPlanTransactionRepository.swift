import Foundation

// MARK: - MockTaskPlanTransactionRepository

@MainActor
final class MockTaskPlanTransactionRepository: TaskPlanTransactionRepository {
    private let tasks: MockRoomTaskRepository
    private let rooms: MockRoomRepository
    private let scheduled: MockScheduledTaskRepository

    init(tasks: MockRoomTaskRepository, rooms: MockRoomRepository, scheduled: MockScheduledTaskRepository) {
        self.tasks = tasks
        self.rooms = rooms
        self.scheduled = scheduled
    }

    func apply(task: RoomTask, schedule: ScheduleMutation) throws {
        guard let index = tasks.items.firstIndex(where: { $0.id == task.id }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        guard let room = try rooms.fetch(by: task.roomId) else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        let updated = RoomTaskMapper().toEntity(task, roomEntity: room)
        let mapper = ScheduledTaskMapper()
        try scheduled.apply(updates: schedule.occurrencesToUpdate.map(mapper.toEntity),
                            insertions: schedule.occurrencesToCreate.map(mapper.toEntity))
        tasks.items[index] = updated
    }
}
