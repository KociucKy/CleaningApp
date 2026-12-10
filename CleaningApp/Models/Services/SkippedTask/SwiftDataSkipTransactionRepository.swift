import Foundation
import SwiftData

// MARK: - SwiftDataSkipTransactionRepository

@MainActor
final class SwiftDataSkipTransactionRepository: SkipTransactionRepository {
    private let container: ModelContainer
    private let scheduledMapper = ScheduledTaskMapper()
    private let skippedMapper = SkippedTaskMapper()

    init(container: ModelContainer) {
        self.container = container
    }

    func apply(schedule: ScheduleMutation, history: SkipHistoryChange) throws {
        let context = container.mainContext
        guard !context.hasChanges else {
            throw CleaningScheduleCoordinatorError.pendingPersistenceChanges
        }
        do {
            try context.transaction {
                try validate(schedule: schedule, history: history, in: context)
                try apply(history, in: context)
                try apply(schedule, in: context)
            }
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Private

    private func validate(schedule: ScheduleMutation, history: SkipHistoryChange, in context: ModelContext) throws {
        let item = history.history
        guard let occurrenceID = item.scheduledTaskId else {
            throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
        }
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == occurrenceID })
        let occurrences = try context.fetch(descriptor)
        guard let occurrence = occurrences.first else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        let updates = schedule.occurrencesToUpdate.filter { $0.id == occurrenceID }
        let updateIDs = schedule.occurrencesToUpdate.map(\.id)
        guard occurrences.count == 1,
              Set(updateIDs).count == updateIDs.count,
              occurrence.taskId == item.taskId,
              occurrence.originalScheduledDate == item.originalDate,
              occurrence.statusEncoded == history.expectedStatus.rawValue,
              updates.count == 1,
              updates.first?.taskId == item.taskId,
              updates.first?.status == history.resultingStatus else {
            throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
        }
    }

    private func apply(_ change: SkipHistoryChange, in context: ModelContext) throws {
        let item = change.history
        let itemID = item.id
        let occurrenceID = item.scheduledTaskId
        let byID = FetchDescriptor<SkippedTaskEntity>(predicate: #Predicate { $0.id == itemID })
        let byOccurrence = FetchDescriptor<SkippedTaskEntity>(
            predicate: #Predicate { $0.scheduledTaskId == occurrenceID }
        )
        let matches = try context.fetch(byOccurrence)
        switch change {
        case .insert:
            guard matches.isEmpty, try context.fetch(byID).isEmpty else {
                throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
            }
            context.insert(skippedMapper.toEntity(item))
        case .delete:
            guard matches.count == 1, let entity = matches.first,
                  entity.id == itemID, entity.taskId == item.taskId,
                  try context.fetch(byID).count == 1 else {
                throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
            }
            context.delete(entity)
        }
    }

    private func apply(_ schedule: ScheduleMutation, in context: ModelContext) throws {
        for item in schedule.occurrencesToUpdate {
            let id = item.id
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
            let matches = try context.fetch(descriptor)
            guard let existing = matches.first else {
                throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
            }
            guard matches.count == 1 else {
                throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
            }
            existing.taskId = item.taskId
            existing.scheduledDate = item.scheduledDate
            existing.originalScheduledDate = item.originalScheduledDate
            existing.statusEncoded = item.status.rawValue
            existing.sourceOccurrenceId = item.sourceOccurrenceId
            existing.createdAt = item.createdAt
            existing.updatedAt = item.updatedAt
        }
        for item in schedule.occurrencesToCreate {
            let id = item.id
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
            guard try context.fetch(descriptor).isEmpty else {
                throw CleaningScheduleCoordinatorError.duplicateScheduledTask
            }
            context.insert(scheduledMapper.toEntity(item))
        }
    }
}
