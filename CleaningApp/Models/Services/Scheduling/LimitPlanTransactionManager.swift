import Foundation

// MARK: - LimitPlanTransactionManager

@MainActor
final class LimitPlanTransactionManager {
    // MARK: - Properties

    private let repository: any LimitPlanTransactionRepository

    // MARK: - Init

    init(repository: any LimitPlanTransactionRepository) {
        self.repository = repository
    }

    // MARK: - Methods

    func fetchLimit() throws -> Int? {
        try repository.fetchLimit()
    }

    func apply(limit: Int, schedule: ScheduleMutation) throws {
        try repository.apply(limit: limit, schedule: schedule)
    }
}
