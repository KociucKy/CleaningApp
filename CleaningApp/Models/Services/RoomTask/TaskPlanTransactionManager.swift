import Foundation

// MARK: - TaskPlanTransactionManager

@MainActor
final class TaskPlanTransactionManager {
    // MARK: - Properties

    private let repository: any TaskPlanTransactionRepository

    // MARK: - Init

    init(repository: any TaskPlanTransactionRepository) {
        self.repository = repository
    }

    // MARK: - Methods

    func apply(task: RoomTask, schedule: ScheduleMutation) throws {
        try repository.apply(task: task, schedule: schedule)
    }
}
