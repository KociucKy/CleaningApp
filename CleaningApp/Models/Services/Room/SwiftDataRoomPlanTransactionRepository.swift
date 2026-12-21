import Foundation
import SwiftData

// MARK: - SwiftDataRoomPlanTransactionRepository

@MainActor
final class SwiftDataRoomPlanTransactionRepository: RoomPlanTransactionRepository {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    func apply(change: RoomStructureChange, deletingOccurrencesFor taskIDs: Set<UUID>,
               schedule: ScheduleMutation) throws {
        guard !container.mainContext.hasChanges else {
            throw CleaningScheduleCoordinatorError.pendingPersistenceChanges
        }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        try context.transaction {
            try deleteOccurrences(for: taskIDs, in: context)
            try apply(change, in: context)
            try apply(schedule, in: context)
        }
    }

    private func deleteOccurrences(for taskIDs: Set<UUID>, in context: ModelContext) throws {
        let ids = Array(taskIDs)
        for offset in stride(from: 0, to: ids.count, by: 200) {
            let batch = Array(ids[offset ..< min(offset + 200, ids.count)])
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { batch.contains($0.taskId) })
            for occurrence in try context.fetch(descriptor) { context.delete(occurrence) }
        }
    }

    private func apply(_ change: RoomStructureChange, in context: ModelContext) throws {
        switch change {
        case let .saveRoom(room):
            try insertRoom(room, in: context)
        case let .updateRoom(room):
            try updateRoom(room, in: context)
        case let .deleteRoom(id):
            try deleteRoom(id, in: context)
        case let .saveTask(task):
            try insertTask(task, in: context)
        case let .deleteTask(id):
            try deleteTask(id, in: context)
        }
    }

    private func insertRoom(_ room: Room, in context: ModelContext) throws {
        guard try findRoom(room.id, in: context) == nil else {
            throw CleaningScheduleCoordinatorError.duplicateRoom
        }
        context.insert(RoomMapper().toEntity(room))
    }

    private func updateRoom(_ room: Room, in context: ModelContext) throws {
        guard let entity = try findRoom(room.id, in: context) else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        entity.name = room.name
        entity.icon = room.kind.rawValue
        entity.isCustom = room.isCustom
        entity.customIcon = room.customIcon
        entity.createdAt = room.createdAt
    }

    private func deleteRoom(_ id: UUID, in context: ModelContext) throws {
        if let room = try findRoom(id, in: context) { context.delete(room) }
    }

    private func insertTask(_ task: RoomTask, in context: ModelContext) throws {
        guard try findTask(task.id, in: context) == nil else {
            throw CleaningScheduleCoordinatorError.duplicateRoomTask
        }
        guard let room = try findRoom(task.roomId, in: context) else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        context.insert(RoomTaskMapper().toEntity(task, roomEntity: room))
    }

    private func deleteTask(_ id: UUID, in context: ModelContext) throws {
        if let task = try findTask(id, in: context) { context.delete(task) }
    }

    private func apply(_ schedule: ScheduleMutation, in context: ModelContext) throws {
        var lookup = try ScheduledTaskEntityLookup(
            ids: schedule.occurrencesToUpdate.map(\.id) + schedule.occurrencesToCreate.map(\.id), context: context
        )
        let mapper = ScheduledTaskMapper()
        for item in schedule.occurrencesToUpdate {
            guard let entity = lookup.matches(for: item.id).first else {
                throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
            }
            entity.taskId = item.taskId
            entity.scheduledDate = item.scheduledDate
            entity.originalScheduledDate = item.originalScheduledDate
            entity.statusEncoded = item.status.rawValue
            entity.sourceOccurrenceId = item.sourceOccurrenceId
            entity.createdAt = item.createdAt
            entity.updatedAt = item.updatedAt
        }
        for item in schedule.occurrencesToCreate {
            guard lookup.reserveInsertion(for: item.id) else {
                throw CleaningScheduleCoordinatorError.duplicateScheduledTask
            }
            context.insert(mapper.toEntity(item))
        }
    }

    private func findRoom(_ id: UUID, in context: ModelContext) throws -> RoomEntity? {
        let descriptor = FetchDescriptor<RoomEntity>(predicate: #Predicate { $0.id == id })
        return try context.fetch(descriptor).first
    }

    private func findTask(_ id: UUID, in context: ModelContext) throws -> RoomTaskEntity? {
        let descriptor = FetchDescriptor<RoomTaskEntity>(predicate: #Predicate { $0.id == id })
        return try context.fetch(descriptor).first
    }
}
