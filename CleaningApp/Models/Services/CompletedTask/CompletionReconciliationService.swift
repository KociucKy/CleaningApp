import Foundation

// MARK: - CompletionReconciliationService

@MainActor
final class CompletionReconciliationService {
    private let roomTaskManager: RoomTaskManager
    private let scheduledTaskManager: ScheduledTaskManager
    private let completedTaskManager: CompletedTaskManager
    private let completionTransaction: any CompletionTransactionRepository
    private let calendar: Calendar

    init(
        roomTaskManager: RoomTaskManager,
        scheduledTaskManager: ScheduledTaskManager,
        completedTaskManager: CompletedTaskManager,
        completionTransaction: any CompletionTransactionRepository,
        calendar: Calendar = .current
    ) {
        self.roomTaskManager = roomTaskManager
        self.scheduledTaskManager = scheduledTaskManager
        self.completedTaskManager = completedTaskManager
        self.completionTransaction = completionTransaction
        self.calendar = calendar
    }

    func record(_ item: CompletedTask, recordedAt: Date) throws {
        guard item.completedAt <= recordedAt else {
            throw CleaningScheduleCoordinatorError.completionDateInFuture
        }
        guard let task = try roomTaskManager.fetchAll().first(where: { $0.id == item.taskId }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        guard let room = try roomTaskManager.fetchRoom(for: task.roomId) else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        let completionDay = calendar.startOfDay(for: item.completedAt)
        let occurrence = try scheduledTaskManager.fetchAll(for: task.id).filter {
            $0.status == .planned && calendar.startOfDay(for: $0.scheduledDate) >= completionDay
        }.sorted {
            if $0.scheduledDate != $1.scheduledDate {
                return $0.scheduledDate < $1.scheduledDate
            }
            return $0.createdAt == $1.createdAt
                ? $0.id.uuidString < $1.id.uuidString : $0.createdAt < $1.createdAt
        }.first
        if occurrence != nil {
            let allOccurrences = try scheduledTaskManager.fetchAll()
            guard SchedulingOccurrenceAnalyzer().hasValidChain(for: task.id, in: allOccurrences) else {
                throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
            }
        }
        if let occurrence,
           try completedTaskManager.fetchAll().contains(where: { $0.scheduledTaskId == occurrence.id }) {
            throw CleaningScheduleCoordinatorError.duplicateCompletionHistory
        }
        var updates: [ScheduledTask] = []
        if var occurrence {
            occurrence.status = .completed
            occurrence.updatedAt = recordedAt
            updates.append(occurrence)
        }
        let completion = CompletedTask(
            id: item.id,
            taskId: task.id,
            roomId: room.id,
            roomName: room.name,
            taskName: task.name,
            scheduledTaskId: occurrence?.id,
            completedAt: item.completedAt,
            measuredDuration: item.measuredDuration
        )
        try completionTransaction.apply(
            schedule: ScheduleMutation(occurrencesToUpdate: updates),
            inserting: completion,
            deleting: nil
        )
    }

    func edit(_ item: CompletedTask, editedAt: Date) throws {
        guard item.completedAt <= editedAt else {
            throw CleaningScheduleCoordinatorError.completionDateInFuture
        }
        guard let stored = try completedTaskManager.fetchSingle(for: item.id) else {
            throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
        }
        if let occurrenceID = stored.scheduledTaskId,
           let occurrence = try scheduledTaskManager.fetchSingle(for: occurrenceID) {
            guard occurrence.taskId == stored.taskId else {
                throw CleaningScheduleCoordinatorError.completionDoesNotMatchScheduledTask
            }
            guard occurrence.status == .completed else {
                throw CleaningScheduleCoordinatorError.scheduledTaskIsNotCompleted
            }
        }
        let updated = CompletedTask(
            id: stored.id,
            taskId: stored.taskId,
            roomId: stored.roomId,
            roomName: stored.roomName,
            taskName: stored.taskName,
            scheduledTaskId: stored.scheduledTaskId,
            completedAt: item.completedAt,
            measuredDuration: stored.measuredDuration
        )
        try completionTransaction.apply(
            schedule: ScheduleMutation(),
            inserting: nil,
            deleting: nil,
            updating: updated
        )
    }

    func deleteHistoryOnly(id: UUID) throws {
        guard let completion = try completedTaskManager.fetchSingle(for: id) else {
            throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
        }
        if let occurrenceID = completion.scheduledTaskId,
           try scheduledTaskManager.fetchSingle(for: occurrenceID) != nil {
            throw CleaningScheduleCoordinatorError.completionDoesNotMatchScheduledTask
        }
        try completionTransaction.apply(schedule: ScheduleMutation(), inserting: nil, deleting: completion)
    }
}
