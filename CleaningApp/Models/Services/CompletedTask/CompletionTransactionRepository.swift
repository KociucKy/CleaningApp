import Foundation

// MARK: - CompletionTransactionRepository

@MainActor
protocol CompletionTransactionRepository {
    func apply(
        schedule: ScheduleMutation,
        inserting completionToInsert: CompletedTask?,
        deleting completionToDelete: CompletedTask?
    ) throws
}
