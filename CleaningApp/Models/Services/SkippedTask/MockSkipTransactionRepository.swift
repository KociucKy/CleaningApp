import Foundation

// MARK: - MockSkipTransactionRepository

@MainActor
final class MockSkipTransactionRepository: SkipTransactionRepository {
    private let scheduledRepository: MockScheduledTaskRepository
    private let skippedRepository: MockSkippedTaskRepository

    init(scheduledRepository: MockScheduledTaskRepository, skippedRepository: MockSkippedTaskRepository) {
        self.scheduledRepository = scheduledRepository
        self.skippedRepository = skippedRepository
    }

    func apply(schedule: ScheduleMutation, history: SkipHistoryChange) throws {
        let item = history.history
        guard let occurrenceID = item.scheduledTaskId else {
            throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
        }
        guard let occurrence = try scheduledRepository.fetchSingle(for: occurrenceID) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        let updates = schedule.occurrencesToUpdate.filter { $0.id == occurrenceID }
        let updateIDs = schedule.occurrencesToUpdate.map(\.id)
        guard scheduledRepository.items.filter({ $0.id == occurrenceID }).count == 1,
              Set(updateIDs).count == updateIDs.count,
              occurrence.taskId == item.taskId,
              occurrence.originalScheduledDate == item.originalDate,
              occurrence.statusEncoded == history.expectedStatus.rawValue,
              updates.count == 1,
              updates.first?.taskId == item.taskId,
              updates.first?.status == history.resultingStatus else {
            throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
        }
        var skipped = skippedRepository.items
        let matches = skipped.filter { $0.scheduledTaskId == occurrenceID }
        switch history {
        case .insert:
            guard matches.isEmpty, !skipped.contains(where: { $0.id == item.id }) else {
                throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
            }
            skipped.append(SkippedTaskMapper().toEntity(item))
        case .delete:
            guard matches.count == 1, let match = matches.first,
                  match.id == item.id, match.taskId == item.taskId,
                  skipped.filter({ $0.id == item.id }).count == 1,
                  let index = skipped.firstIndex(where: { $0.id == item.id }) else {
                throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
            }
            skipped.remove(at: index)
        }
        let mapper = ScheduledTaskMapper()
        for update in schedule.occurrencesToUpdate {
            let matches = scheduledRepository.items.filter { $0.id == update.id }
            guard matches.count <= 1 else {
                throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
            }
        }
        try scheduledRepository.apply(
            updates: schedule.occurrencesToUpdate.map(mapper.toEntity),
            insertions: schedule.occurrencesToCreate.map(mapper.toEntity)
        )
        skippedRepository.items = skipped
    }
}
