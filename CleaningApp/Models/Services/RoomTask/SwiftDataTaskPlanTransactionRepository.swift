import Foundation
import SwiftData

// MARK: - SwiftDataTaskPlanTransactionRepository

@MainActor
final class SwiftDataTaskPlanTransactionRepository: TaskPlanTransactionRepository {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    func apply(task: RoomTask, schedule: ScheduleMutation) throws {
        let context = container.mainContext
        guard !context.hasChanges else { throw CleaningScheduleCoordinatorError.pendingPersistenceChanges }
        do {
            try context.transaction {
                try update(task, in: context)
                try apply(schedule, in: context)
            }
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Private

    private func update(_ task: RoomTask, in context: ModelContext) throws {
        let taskID = task.id
        let taskDescriptor = FetchDescriptor<RoomTaskEntity>(predicate: #Predicate { $0.id == taskID })
        guard let entity = try context.fetch(taskDescriptor).first else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        let roomID = task.roomId
        let roomDescriptor = FetchDescriptor<RoomEntity>(predicate: #Predicate { $0.id == roomID })
        guard let room = try context.fetch(roomDescriptor).first else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        entity.name = task.name
        entity.room = room
        entity.frequencyEncoded = FrequencyEncoder().encode(task.frequency)
        entity.estimatedDuration = task.estimatedDuration.rawValue
        entity.learnedDuration = task.learnedDuration
        entity.createdAt = task.createdAt
    }

    private func apply(_ schedule: ScheduleMutation, in context: ModelContext) throws {
        let mapper = ScheduledTaskMapper()
        for item in schedule.occurrencesToUpdate {
            let id = item.id
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
            guard let entity = try context.fetch(descriptor).first else {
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
            let id = item.id
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
            guard try context.fetch(descriptor).isEmpty else {
                throw CleaningScheduleCoordinatorError.duplicateScheduledTask
            }
            context.insert(mapper.toEntity(item))
        }
    }
}
