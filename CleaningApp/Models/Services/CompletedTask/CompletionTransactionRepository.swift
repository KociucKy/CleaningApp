import Foundation

// MARK: - CompletionTransactionRepository

@MainActor
protocol CompletionTransactionRepository {
    func apply(
        schedule: ScheduleMutation,
        inserting completionToInsert: CompletedTask?,
        deleting completionToDelete: CompletedTask?,
        updating completionToUpdate: CompletedTask?
    ) throws
}

extension CompletionTransactionRepository {
    func apply(
        schedule: ScheduleMutation,
        inserting completionToInsert: CompletedTask?,
        deleting completionToDelete: CompletedTask?
    ) throws {
        try apply(schedule: schedule, inserting: completionToInsert, deleting: completionToDelete, updating: nil)
    }
}
