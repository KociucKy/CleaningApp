import Foundation

// MARK: - LimitPlanTransactionRepository

@MainActor
protocol LimitPlanTransactionRepository {
    func fetchSettings() throws -> ScheduleSettings?
    func apply(settings: ScheduleSettings, schedule: ScheduleMutation) throws
}
