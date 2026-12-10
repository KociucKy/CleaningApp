import Foundation

// MARK: - MockCompletionTransactionRepository

@MainActor
final class MockCompletionTransactionRepository: CompletionTransactionRepository {
    private let scheduledRepository: MockScheduledTaskRepository
    private let completedRepository: MockCompletedTaskRepository

    init(scheduledRepository: MockScheduledTaskRepository, completedRepository: MockCompletedTaskRepository) {
        self.scheduledRepository = scheduledRepository
        self.completedRepository = completedRepository
    }

    func apply(
        schedule: ScheduleMutation,
        inserting completionToInsert: CompletedTask?,
        deleting completionToDelete: CompletedTask?,
        updating completionToUpdate: CompletedTask?
    ) throws {
        let scheduledMapper = ScheduledTaskMapper()
        let completionMapper = CompletedTaskMapper()
        var completions = completedRepository.items
        if let completionToInsert {
            guard !completions.contains(where: { $0.id == completionToInsert.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateCompletionHistory
            }
            completions.append(completionMapper.toEntity(completionToInsert))
        }
        if let completionToDelete {
            guard let index = completions.firstIndex(where: { $0.id == completionToDelete.id }) else {
                throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
            }
            completions.remove(at: index)
        }
        if let completionToUpdate {
            guard let index = completions.firstIndex(where: { $0.id == completionToUpdate.id }) else {
                throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
            }
            completions[index] = completionMapper.toEntity(completionToUpdate)
        }
        try scheduledRepository.apply(
            updates: schedule.occurrencesToUpdate.map(scheduledMapper.toEntity),
            insertions: schedule.occurrencesToCreate.map(scheduledMapper.toEntity)
        )
        completedRepository.items = completions
    }
}
