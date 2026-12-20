import Foundation

// MARK: - MockLimitPlanTransactionRepository

@MainActor
final class MockLimitPlanTransactionRepository: LimitPlanTransactionRepository {
    // MARK: - Properties

    private let scheduled: any ScheduledTaskRepository
    private let mapper = ScheduledTaskMapper()
    private var limit: Int?

    // MARK: - Init

    init(scheduled: any ScheduledTaskRepository, limit: Int? = nil) {
        self.scheduled = scheduled
        self.limit = limit
    }

    // MARK: - Methods

    func fetchLimit() throws -> Int? {
        limit
    }

    func apply(limit: Int, schedule: ScheduleMutation) throws {
        try scheduled.apply(updates: schedule.occurrencesToUpdate.map(mapper.toEntity),
                            insertions: schedule.occurrencesToCreate.map(mapper.toEntity))
        self.limit = limit
    }
}
