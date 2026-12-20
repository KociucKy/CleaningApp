import Foundation

// MARK: - LimitPlanTransactionRepository

@MainActor
protocol LimitPlanTransactionRepository {
    func fetchLimit() throws -> Int?
    func apply(limit: Int, schedule: ScheduleMutation) throws
}
