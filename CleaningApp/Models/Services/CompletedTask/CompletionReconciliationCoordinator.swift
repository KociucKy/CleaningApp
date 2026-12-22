import Foundation

// MARK: - CompletionReconciliationCoordinator

@MainActor
final class CompletionReconciliationCoordinator {
    private let roomTaskManager: RoomTaskManager
    private let scheduledTaskManager: ScheduledTaskManager
    private let completedTaskManager: CompletedTaskManager
    private let skippedTaskManager: SkippedTaskManager
    private let schedulingService: SchedulingService
    private let completionLoader: SchedulingCompletionLoader
    private let completionTransaction: CompletionTransactionManager
    private let calendar: Calendar

    init(
        roomTaskManager: RoomTaskManager,
        scheduledTaskManager: ScheduledTaskManager,
        completedTaskManager: CompletedTaskManager,
        skippedTaskManager: SkippedTaskManager,
        completionTransaction: CompletionTransactionManager,
        schedulingService: SchedulingService = SchedulingService(),
        recurrenceCalculator: any SchedulingRecurrenceRuleProviding = SchedulingRecurrenceCalculator(),
        calendar: Calendar = .current
    ) {
        self.roomTaskManager = roomTaskManager
        self.scheduledTaskManager = scheduledTaskManager
        self.completedTaskManager = completedTaskManager
        self.skippedTaskManager = skippedTaskManager
        self.schedulingService = schedulingService
        completionLoader = SchedulingCompletionLoader(completed: completedTaskManager, scheduler: schedulingService,
                                                      recurrenceCalculator: recurrenceCalculator)
        self.completionTransaction = completionTransaction
        self.calendar = calendar
    }

    /// Records a room-task completion and links it to the earliest planned occurrence on or after its completion day.
    /// If there is no eligible occurrence, the completion is saved as history only. The task and room names are
    /// captured from their current records, and any linked occurrence is marked completed in the same transaction.
    /// Throws if the completion date is after `recordedAt`, required records are missing, the occurrence chain or
    /// completion history is invalid, or persistence fails.
    func record(_ item: CompletedTask, recordedAt: Date) throws {
        try validateDate(item.completedAt, recordedAt: recordedAt)
        let task = try findTask(item.taskId)
        let room = try findRoom(task.roomId)
        let completionDay = calendar.startOfDay(for: item.completedAt)
        let occurrence = try scheduledTaskManager.fetchAll(for: task.id).filter {
            $0.status == .planned && calendar.startOfDay(for: $0.scheduledDate) >= completionDay
        }.sorted {
            if $0.scheduledDate != $1.scheduledDate { return $0.scheduledDate < $1.scheduledDate }
            return $0.createdAt == $1.createdAt
                ? $0.id.uuidString < $1.id.uuidString : $0.createdAt < $1.createdAt
        }.first
        try persist(item, task: task, room: room, occurrence: occurrence, updatedAt: recordedAt)
    }

    /// Completes the specified planned occurrence and saves linked completion history in the same transaction.
    /// The selected occurrence may be on a different day from `completedAt`; its task and room names are captured.
    /// Throws if `completedAt` is after `recordedAt`, the occurrence or its task or room is unavailable, the
    /// occurrence is not planned, its chain or completion history is invalid, or persistence fails.
    func complete(scheduledTaskId: UUID, completedAt: Date, recordedAt: Date,
                  measuredDuration: Int? = nil) throws {
        try validateDate(completedAt, recordedAt: recordedAt)
        guard let occurrence = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard occurrence.status == .planned else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotPlanned
        }
        let task = try findTask(occurrence.taskId)
        let room = try findRoom(task.roomId)
        let completion = CompletedTask(taskId: task.id, completedAt: completedAt, measuredDuration: measuredDuration)
        try persist(completion, task: task, room: room, occurrence: occurrence, updatedAt: completedAt)
    }

    private func persist(_ item: CompletedTask, task: RoomTask, room: Room, occurrence: ScheduledTask?,
                         updatedAt: Date) throws {
        if let occurrence {
            let allOccurrences = try scheduledTaskManager.fetchAll()
            guard SchedulingOccurrenceAnalyzer().hasValidChain(for: task.id, in: allOccurrences) else {
                throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
            }
            guard try completedTaskManager.fetchAll(linkedTo: occurrence.id).isEmpty else {
                throw CleaningScheduleCoordinatorError.duplicateCompletionHistory
            }
        }
        var updates: [ScheduledTask] = []
        if var occurrence {
            occurrence.status = .completed
            occurrence.updatedAt = updatedAt
            updates.append(occurrence)
        }
        let completion = CompletedTask(
            id: item.id, taskId: task.id, roomId: room.id, roomName: room.name, taskName: task.name,
            scheduledTaskId: occurrence?.id, completedAt: item.completedAt, measuredDuration: item.measuredDuration
        )
        try completionTransaction.apply(schedule: ScheduleMutation(occurrencesToUpdate: updates),
                                        inserting: completion, deleting: nil)
    }

    private func validateDate(_ completedAt: Date, recordedAt: Date) throws {
        guard completedAt <= recordedAt else { throw CleaningScheduleCoordinatorError.completionDateInFuture }
    }

    private func findTask(_ id: UUID) throws -> RoomTask {
        guard let task = try roomTaskManager.fetchAll().first(where: { $0.id == id }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        return task
    }

    private func findRoom(_ id: UUID) throws -> Room {
        guard let room = try roomTaskManager.fetchRoom(for: id) else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        return room
    }

    /// Changes only the completion date of the stored record identified by `item.id`.
    /// Existing task, room, occurrence, and duration data are preserved; the schedule is not replanned.
    /// If the linked occurrence still exists, it must belong to the same task and be completed.
    /// Throws if the new date is after `editedAt`, the history or linked occurrence is inconsistent, or saving fails.
    func edit(_ item: CompletedTask, editedAt: Date) throws {
        try validateDate(item.completedAt, recordedAt: editedAt)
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

    /// Undoes a Schedule entry: deletes history-only entries or restores an occurrence and removes its history.
    /// When `historyOnlyCompletionID` is present it must equal `id` and have no existing linked occurrence;
    /// otherwise `id` identifies the completed scheduled occurrence.
    /// Throws for missing or inconsistent records, or if the transaction fails.
    func undo(id: UUID, historyOnlyCompletionID: UUID?, undoneAt: Date, dailyLimit: Int) throws {
        if let historyOnlyCompletionID {
            guard id == historyOnlyCompletionID else {
                throw CleaningScheduleCoordinatorError.completionDoesNotMatchScheduledTask
            }
            try deleteHistoryOnly(id: historyOnlyCompletionID)
            return
        }
        _ = try uncomplete(scheduledTaskId: id, uncompletedAt: undoneAt, dailyLimit: dailyLimit)
    }

    /// Restores a completed occurrence to planned and removes its linked completion in one transaction.
    /// If the occurrence was scheduled before the day of `uncompletedAt`, the current plan is also recalculated
    /// using `dailyLimit`, which may postpone it. The returned mutation does not describe every persisted change.
    /// Throws if the occurrence or completion is missing or inconsistent, or if planning or persistence fails.
    func uncomplete(
        scheduledTaskId: UUID,
        uncompletedAt: Date,
        dailyLimit: Int
    ) throws -> ScheduleMutation {
        guard let scheduledTask = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard scheduledTask.status == .completed else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotCompleted
        }
        guard let completedTask = try completedTaskManager.fetchAll(linkedTo: scheduledTaskId).first else {
            throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
        }

        return try restore(scheduledTask, deleting: completedTask, at: uncompletedAt, dailyLimit: dailyLimit)
    }

    /// Deletes the stored completion identified by `item.id`.
    /// A matching linked occurrence is restored; elapsed occurrences also trigger recalculation of the current plan.
    /// History without an existing occurrence is deleted on its own. Changes are committed in one transaction.
    /// Throws if the history is missing, an existing linked occurrence is inconsistent, or persistence fails.
    func deleteCompletion(_ item: CompletedTask, deletedAt: Date, dailyLimit: Int) throws {
        guard let stored = try completedTaskManager.fetchSingle(for: item.id) else {
            throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
        }
        guard let occurrenceID = stored.scheduledTaskId,
              let occurrence = try scheduledTaskManager.fetchSingle(for: occurrenceID) else {
            try completionTransaction.apply(schedule: ScheduleMutation(), inserting: nil, deleting: stored)
            return
        }
        guard occurrence.taskId == stored.taskId else {
            throw CleaningScheduleCoordinatorError.completionDoesNotMatchScheduledTask
        }
        guard occurrence.status == .completed else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotCompleted
        }
        _ = try restore(occurrence, deleting: stored, at: deletedAt, dailyLimit: dailyLimit)
    }

    private func restore(
        _ occurrence: ScheduledTask,
        deleting completedTask: CompletedTask,
        at date: Date,
        dailyLimit: Int
    ) throws -> ScheduleMutation {
        guard occurrence.taskId == completedTask.taskId else {
            throw CleaningScheduleCoordinatorError.completionDoesNotMatchScheduledTask
        }
        var restored = occurrence
        restored.status = .planned
        restored.updatedAt = date
        var mutation = ScheduleMutation()
        if restored.scheduledDate < calendar.startOfDay(for: date) {
            let occurrences = try scheduledTaskManager.fetchAll().map { $0.id == restored.id ? restored : $0 }
            let tasks = try roomTaskManager.fetchAll()
            mutation = schedulingService.makeMutation(input: SchedulingInput(
                tasks: tasks,
                scheduledTasks: occurrences,
                completedTasks: try completionLoader.load(tasks: tasks, occurrences: occurrences,
                                                          today: date, calendar: calendar,
                                                          excludingCompletionIDs: [completedTask.id]),
                skippedTasks: try skippedTaskManager.fetchAll(),
                today: date,
                dailyLimit: dailyLimit,
                calendar: calendar,
                freshStartDate: try schedulingService.fetchFreshStartDate()
            ))
        }
        let updated = mutation.occurrencesToUpdate.first(where: { $0.id == restored.id }) ?? restored
        let otherUpdates = mutation.occurrencesToUpdate.filter { $0.id != restored.id }
        try completionTransaction.apply(
            schedule: ScheduleMutation(
                occurrencesToCreate: mutation.occurrencesToCreate,
                occurrencesToUpdate: [updated] + otherUpdates
            ),
            inserting: nil,
            deleting: completedTask
        )
        return mutation
    }

    private func deleteHistoryOnly(id: UUID) throws {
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
