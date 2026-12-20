import Foundation

// MARK: - RoomPlanTransactionManager

@MainActor
final class RoomPlanTransactionManager {
    // MARK: - Properties

    private let repository: any RoomPlanTransactionRepository
    private let changes: ScheduleChangeTracker?

    // MARK: - Init

    init(repository: any RoomPlanTransactionRepository, changes: ScheduleChangeTracker? = nil) {
        self.repository = repository
        self.changes = changes
    }

    // MARK: - Methods

    func apply(change: RoomStructureChange, deletingOccurrencesFor taskIDs: Set<UUID>,
               schedule: ScheduleMutation) throws {
        try repository.apply(change: change, deletingOccurrencesFor: taskIDs, schedule: schedule)
        changes?.didChange()
    }
}
