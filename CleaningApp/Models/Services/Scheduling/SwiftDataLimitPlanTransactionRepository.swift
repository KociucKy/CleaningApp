import Foundation
import SwiftData

// MARK: - SwiftDataLimitPlanTransactionRepository

@MainActor
final class SwiftDataLimitPlanTransactionRepository: LimitPlanTransactionRepository {
    // MARK: - Properties

    private let container: ModelContainer
    private let mapper = ScheduledTaskMapper()
    private let settingsMapper: ScheduleSettingsMapper

    // MARK: - Init

    init(container: ModelContainer, settingsMapper: ScheduleSettingsMapper = ScheduleSettingsMapper()) {
        self.container = container
        self.settingsMapper = settingsMapper
    }

    // MARK: - Methods

    func fetchSettings() throws -> ScheduleSettings? {
        try fetchUniqueSettingsEntity(in: container.mainContext).map(settingsMapper.toDomain)
    }

    func apply(settings: ScheduleSettings, schedule: ScheduleMutation) throws {
        let context = container.mainContext
        guard !context.hasChanges else { throw CleaningScheduleCoordinatorError.pendingPersistenceChanges }
        do {
            try context.transaction {
                try apply(schedule, in: context)
                if let existing = try fetchUniqueSettingsEntity(in: context) {
                    existing.dailyLimit = settings.dailyLimit
                    existing.freshStartDate = settings.freshStartDate
                } else {
                    context.insert(settingsMapper.toEntity(settings))
                }
            }
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Private

    private func fetchUniqueSettingsEntity(in context: ModelContext) throws -> ScheduleSettingsEntity? {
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
