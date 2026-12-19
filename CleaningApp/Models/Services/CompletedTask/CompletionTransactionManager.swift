import Foundation

// MARK: - CompletionTransactionManager

@MainActor
final class CompletionTransactionManager {
    // MARK: - Properties

    private let repository: any CompletionTransactionRepository

    // MARK: - Init

    init(repository: any CompletionTransactionRepository) {
        self.repository = repository
    }

    // MARK: - Methods

    func apply(schedule: ScheduleMutation, inserting: CompletedTask?, deleting: CompletedTask?,
               updating: CompletedTask? = nil) throws {
        try repository.apply(schedule: schedule, inserting: inserting, deleting: deleting, updating: updating)
    }
}
