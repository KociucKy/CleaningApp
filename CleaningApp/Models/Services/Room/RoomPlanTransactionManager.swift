import Foundation

// MARK: - RoomPlanTransactionManager

@MainActor
final class RoomPlanTransactionManager {
    // MARK: - Properties

    private let repository: any RoomPlanTransactionRepository

    // MARK: - Init

    init(repository: any RoomPlanTransactionRepository) {
        self.repository = repository
    }

    // MARK: - Methods

    func apply(change: RoomStructureChange, deletingOccurrencesFor taskIDs: Set<UUID>,
               schedule: ScheduleMutation) throws {
        try repository.apply(change: change, deletingOccurrencesFor: taskIDs, schedule: schedule)
    }
}
