import Foundation

// MARK: - SkipTransactionRepository

@MainActor
protocol SkipTransactionRepository {
    func apply(schedule: ScheduleMutation, history: SkipHistoryChange) throws
}
