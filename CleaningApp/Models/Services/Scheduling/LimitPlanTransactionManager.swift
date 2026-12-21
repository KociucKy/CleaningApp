import Foundation

// MARK: - LimitPlanTransactionManager

@MainActor
final class LimitPlanTransactionManager {
    // MARK: - Properties

    private let repository: any LimitPlanTransactionRepository
    private let changes: ScheduleChangeTracker?

    // MARK: - Init

    init(repository: any LimitPlanTransactionRepository, changes: ScheduleChangeTracker? = nil) {
        self.repository = repository
        self.changes = changes
    }

    // MARK: - Methods

    func fetchSettings() throws -> ScheduleSettings? {
        try repository.fetchSettings()
    }

    func apply(settings: ScheduleSettings, schedule: ScheduleMutation) throws {
        try repository.apply(settings: settings, schedule: schedule)
        changes?.didChange()
    }
}
