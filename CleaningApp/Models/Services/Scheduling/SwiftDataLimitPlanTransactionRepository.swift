import Foundation
import SwiftData

// MARK: - SwiftDataLimitPlanTransactionRepository

@MainActor
final class SwiftDataLimitPlanTransactionRepository: LimitPlanTransactionRepository {
    // MARK: - Properties

    private let container: ModelContainer
    private let mapper = ScheduledTaskMapper()

    // MARK: - Init

    init(container: ModelContainer) {
        self.container = container
    }

    // MARK: - Methods

    func fetchLimit() throws -> Int? {
        try settings(in: container.mainContext)?.dailyLimit
    }

    func apply(limit: Int, schedule: ScheduleMutation) throws {
        let context = container.mainContext
        guard !context.hasChanges else { throw CleaningScheduleCoordinatorError.pendingPersistenceChanges }
        do {
            try context.transaction {
                try apply(schedule, in: context)
                if let existing = try settings(in: context) {
                    existing.dailyLimit = limit
                } else {
                    context.insert(ScheduleSettingsEntity(dailyLimit: limit))
                }
            }
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Private

    private func settings(in context: ModelContext) throws -> ScheduleSettingsEntity? {
        var descriptor = FetchDescriptor<ScheduleSettingsEntity>()
        descriptor.fetchLimit = 2
        let matches = try context.fetch(descriptor)
        guard matches.count <= 1 else { throw CleaningScheduleCoordinatorError.inconsistentScheduleSettings }
        return matches.first
    }

    private func apply(_ schedule: ScheduleMutation, in context: ModelContext) throws {
        var lookup = try ScheduledTaskEntityLookup(
            ids: schedule.occurrencesToUpdate.map(\.id) + schedule.occurrencesToCreate.map(\.id), context: context
        )
        for item in schedule.occurrencesToUpdate {
            guard let entity = lookup.matches(for: item.id).first else {
                throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
            }
            entity.taskId = item.taskId
            entity.scheduledDate = item.scheduledDate
            entity.originalScheduledDate = item.originalScheduledDate
            entity.statusEncoded = item.status.rawValue
            entity.sourceOccurrenceId = item.sourceOccurrenceId
            entity.createdAt = item.createdAt
            entity.updatedAt = item.updatedAt
        }
        for item in schedule.occurrencesToCreate {
            guard lookup.reserveInsertion(for: item.id) else {
                throw CleaningScheduleCoordinatorError.duplicateScheduledTask
            }
            context.insert(mapper.toEntity(item))
        }
    }
}
