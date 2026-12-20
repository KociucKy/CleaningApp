import Foundation

// MARK: - LimitPlanTransactionManager

@MainActor
final class LimitPlanTransactionManager {
    // MARK: - Properties

    private let repository: any LimitPlanTransactionRepository
    private let changes: ScheduleChangeTracker?

    // MARK: - Init

    init(repository: any LimitPlanTransactionRepository, changes: ScheduleChangeTracker? = nil) {
        self.repository = repository
        self.changes = changes
    }

    // MARK: - Methods

    func fetchLimit() throws -> Int? {
        try repository.fetchLimit()
    }

    func apply(limit: Int, schedule: ScheduleMutation) throws {
        try repository.apply(limit: limit, schedule: schedule)
        changes?.didChange()
    }
}
