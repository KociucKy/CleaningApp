import Foundation

// MARK: - TaskPlanTransactionManager

@MainActor
final class TaskPlanTransactionManager {
    // MARK: - Properties

    private let repository: any TaskPlanTransactionRepository
    private let changes: ScheduleChangeTracker?

    // MARK: - Init

    init(repository: any TaskPlanTransactionRepository, changes: ScheduleChangeTracker? = nil) {
        self.repository = repository
        self.changes = changes
    }

    // MARK: - Methods

    func apply(task: RoomTask, schedule: ScheduleMutation) throws {
        try repository.apply(task: task, schedule: schedule)
        changes?.didChange()
    }
}
