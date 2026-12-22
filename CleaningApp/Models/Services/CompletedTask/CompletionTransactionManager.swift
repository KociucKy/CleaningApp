import Foundation

// MARK: - CompletionTransactionManager

@MainActor
final class CompletionTransactionManager {
    // MARK: - Properties

    private let repository: any CompletionTransactionRepository
    private let changes: ScheduleChangeTracker?

    // MARK: - Init

    init(repository: any CompletionTransactionRepository, changes: ScheduleChangeTracker? = nil) {
        self.repository = repository
        self.changes = changes
    }

    // MARK: - Methods

    func apply(schedule: ScheduleMutation, inserting: CompletedTask?, deleting: CompletedTask?,
               updating: CompletedTask? = nil) throws {
        try repository.apply(schedule: schedule, inserting: inserting, deleting: deleting, updating: updating)
        changes?.didChange()
    }
}
