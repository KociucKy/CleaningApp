import Foundation

// MARK: - MockLimitPlanTransactionRepository

@MainActor
final class MockLimitPlanTransactionRepository: LimitPlanTransactionRepository {
    // MARK: - Properties

    private let scheduled: any ScheduledTaskRepository
    private let mapper = ScheduledTaskMapper()
    private var settings: ScheduleSettings?

    // MARK: - Init

    init(scheduled: any ScheduledTaskRepository, limit: Int? = nil) {
        self.scheduled = scheduled
        settings = limit.map { ScheduleSettings(dailyLimit: $0, freshStartDate: nil) }
    }

    // MARK: - Methods

    func fetchSettings() throws -> ScheduleSettings? {
        settings
    }

    func apply(settings: ScheduleSettings, schedule: ScheduleMutation) throws {
        try scheduled.apply(updates: schedule.occurrencesToUpdate.map(mapper.toEntity),
                            insertions: schedule.occurrencesToCreate.map(mapper.toEntity))
        self.settings = settings
    }
}
