import Foundation

// MARK: - RoomPlanTransactionRepository

@MainActor
protocol RoomPlanTransactionRepository {
    func apply(change: RoomStructureChange, deletingOccurrencesFor taskIDs: Set<UUID>,
               schedule: ScheduleMutation) throws
}
