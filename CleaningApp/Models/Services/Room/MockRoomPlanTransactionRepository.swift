import Foundation

// MARK: - MockRoomPlanTransactionRepository

@MainActor
final class MockRoomPlanTransactionRepository: RoomPlanTransactionRepository {
    private let rooms: MockRoomRepository
    private let tasks: MockRoomTaskRepository
    private let scheduled: MockScheduledTaskRepository

    init(rooms: MockRoomRepository, tasks: MockRoomTaskRepository, scheduled: MockScheduledTaskRepository) {
        self.rooms = rooms
        self.tasks = tasks
        self.scheduled = scheduled
    }

    func apply(change: RoomStructureChange, deletingOccurrencesFor taskIDs: Set<UUID>,
               schedule: ScheduleMutation) throws {
        try validate(change)
        let occurrences = try applying(schedule, deletingOccurrencesFor: taskIDs)
        apply(change)
        scheduled.items = occurrences
    }

    private func validate(_ change: RoomStructureChange) throws {
        switch change {
        case let .saveRoom(room):
            guard !rooms.items.contains(where: { $0.id == room.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateRoom
            }
        case let .updateRoom(room):
            guard rooms.items.contains(where: { $0.id == room.id }) else {
                throw CleaningScheduleCoordinatorError.roomNotFound
            }
        case let .saveTask(task):
            guard !tasks.items.contains(where: { $0.id == task.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateRoomTask
            }
            guard rooms.items.contains(where: { $0.id == task.roomId }) else {
                throw CleaningScheduleCoordinatorError.roomNotFound
            }
        case .deleteRoom, .deleteTask:
            break
        }
    }

    private func applying(_ schedule: ScheduleMutation, deletingOccurrencesFor taskIDs: Set<UUID>) throws
        -> [ScheduledTaskEntity] {
        var occurrences = scheduled.items.filter { !taskIDs.contains($0.taskId) }
        let mapper = ScheduledTaskMapper()
        for item in schedule.occurrencesToUpdate {
            guard let index = occurrences.firstIndex(where: { $0.id == item.id }) else {
                throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
            }
            occurrences[index] = mapper.toEntity(item)
        }
        for item in schedule.occurrencesToCreate {
            guard !occurrences.contains(where: { $0.id == item.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateScheduledTask
            }
            occurrences.append(mapper.toEntity(item))
        }
        return occurrences
    }

    private func apply(_ change: RoomStructureChange) {
        switch change {
        case let .saveRoom(room):
            rooms.items.append(RoomMapper().toEntity(room))
        case let .updateRoom(room):
            if let entity = rooms.items.first(where: { $0.id == room.id }) {
                entity.name = room.name
                entity.icon = room.kind.rawValue
                entity.isCustom = room.isCustom
                entity.customIcon = room.customIcon
                entity.createdAt = room.createdAt
            }
        case let .deleteRoom(id):
            tasks.items.removeAll { $0.room?.id == id }
            rooms.items.removeAll { $0.id == id }
        case let .saveTask(task):
            if let room = rooms.items.first(where: { $0.id == task.roomId }) {
                tasks.items.append(RoomTaskMapper().toEntity(task, roomEntity: room))
            }
        case let .deleteTask(id):
            tasks.items.removeAll { $0.id == id }
        }
    }
}
