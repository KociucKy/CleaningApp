import Foundation

// MARK: - SkipTransactionManager

@MainActor
final class SkipTransactionManager {
    // MARK: - Properties

    private let repository: any SkipTransactionRepository

    // MARK: - Init

    init(repository: any SkipTransactionRepository) {
        self.repository = repository
    }

    // MARK: - Methods

    func apply(schedule: ScheduleMutation, history: SkipHistoryChange) throws {
        try repository.apply(schedule: schedule, history: history)
    }
}
