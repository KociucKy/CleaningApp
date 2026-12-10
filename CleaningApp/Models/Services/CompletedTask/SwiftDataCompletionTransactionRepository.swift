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
        deleting completionToDelete: CompletedTask?
    ) throws {
        let context = container.mainContext
        do {
            try context.transaction {
                for occurrence in schedule.occurrencesToUpdate {
                    let id = occurrence.id
                    let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
                    guard let entity = try context.fetch(descriptor).first else {
                        throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
                    }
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
                if let completionToInsert {
                    let id = completionToInsert.id
                    let descriptor = FetchDescriptor<CompletedTaskEntity>(predicate: #Predicate { $0.id == id })
                    guard try context.fetch(descriptor).isEmpty else {
                        throw CleaningScheduleCoordinatorError.duplicateCompletionHistory
                    }
                    context.insert(completionMapper.toEntity(completionToInsert))
                }
                if let completionToDelete {
                    let id = completionToDelete.id
                    let descriptor = FetchDescriptor<CompletedTaskEntity>(predicate: #Predicate { $0.id == id })
                    guard let entity = try context.fetch(descriptor).first else {
                        throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
                    }
                    context.delete(entity)
                }
            }
        } catch {
            context.rollback()
            throw error
        }
    }
}
