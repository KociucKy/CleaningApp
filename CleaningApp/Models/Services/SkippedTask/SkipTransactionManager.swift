import Foundation

// MARK: - SkipTransactionManager

@MainActor
final class SkipTransactionManager {
    // MARK: - Properties

    private let repository: any SkipTransactionRepository
    private let changes: ScheduleChangeTracker?

    // MARK: - Init

    init(repository: any SkipTransactionRepository, changes: ScheduleChangeTracker? = nil) {
        self.repository = repository
        self.changes = changes
    }

    // MARK: - Methods

    func apply(schedule: ScheduleMutation, history: SkipHistoryChange) throws {
        try repository.apply(schedule: schedule, history: history)
        changes?.didChange()
    }
}
