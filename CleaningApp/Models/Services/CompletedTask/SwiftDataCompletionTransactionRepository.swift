import Foundation
import SwiftData

// MARK: - SwiftDataCompletionTransactionRepository

@MainActor
final class SwiftDataCompletionTransactionRepository: CompletionTransactionRepository {
    private let container: ModelContainer
    private let scheduledMapper = ScheduledTaskMapper()
    private let completionMapper = CompletedTaskMapper()

    init(container: ModelContainer) {
        self.container = container
    }

    func apply(
        schedule: ScheduleMutation,
        inserting completionToInsert: CompletedTask?,
        deleting completionToDelete: CompletedTask?,
        updating completionToUpdate: CompletedTask?
    ) throws {
        let context = container.mainContext
        guard !context.hasChanges else { throw CleaningScheduleCoordinatorError.pendingPersistenceChanges }
        do {
            try context.transaction {
                try apply(schedule, in: context)
                if let completionToInsert { try insert(completionToInsert, in: context) }
                if let completionToDelete { try delete(completionToDelete, in: context) }
                if let completionToUpdate { try update(completionToUpdate, in: context) }
            }
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Private

    private func apply(_ schedule: ScheduleMutation, in context: ModelContext) throws {
        for occurrence in schedule.occurrencesToUpdate {
            let id = occurrence.id
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
            guard let entity = try context.fetch(descriptor).first else {
                throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
            }
            entity.scheduledDate = occurrence.scheduledDate
            entity.statusEncoded = occurrence.status.rawValue
            entity.updatedAt = occurrence.updatedAt
        }
        for occurrence in schedule.occurrencesToCreate {
            let id = occurrence.id
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
            guard try context.fetch(descriptor).isEmpty else {
                throw CleaningScheduleCoordinatorError.duplicateScheduledTask
            }
            context.insert(scheduledMapper.toEntity(occurrence))
        }
    }

    private func insert(_ completion: CompletedTask, in context: ModelContext) throws {
        let id = completion.id
        let descriptor = FetchDescriptor<CompletedTaskEntity>(predicate: #Predicate { $0.id == id })
        guard try context.fetch(descriptor).isEmpty else {
            throw CleaningScheduleCoordinatorError.duplicateCompletionHistory
        }
        context.insert(completionMapper.toEntity(completion))
    }

    private func delete(_ completion: CompletedTask, in context: ModelContext) throws {
        context.delete(try entity(for: completion.id, in: context))
    }

    private func update(_ completion: CompletedTask, in context: ModelContext) throws {
        let entity = try entity(for: completion.id, in: context)
        entity.taskId = completion.taskId
        entity.roomId = completion.roomId
        entity.roomName = completion.roomName
        entity.taskName = completion.taskName
        entity.scheduledTaskId = completion.scheduledTaskId
        entity.completedAt = completion.completedAt
        entity.measuredDuration = completion.measuredDuration
    }

    private func entity(for id: UUID, in context: ModelContext) throws -> CompletedTaskEntity {
        let descriptor = FetchDescriptor<CompletedTaskEntity>(predicate: #Predicate { $0.id == id })
        guard let entity = try context.fetch(descriptor).first else {
            throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
        }
        return entity
    }
}
