import Foundation

// MARK: - TaskPlanTransactionRepository

@MainActor
protocol TaskPlanTransactionRepository {
    func apply(task: RoomTask, schedule: ScheduleMutation) throws
}
