import Foundation

// MARK: - CleaningScheduleCoordinator

@MainActor
final class CleaningScheduleCoordinator {
    // MARK: - Properties

    private let roomTaskManager: RoomTaskManager
    private let scheduledTaskManager: ScheduledTaskManager
    private let completedTaskManager: CompletedTaskManager
    private let skippedTaskManager: SkippedTaskManager
    private let completionTransaction: any CompletionTransactionRepository
    private let skipTransaction: any SkipTransactionRepository
    private let schedulingService: SchedulingService
    private let calendar: Calendar

    // MARK: - Init

    init(
        roomTaskManager: RoomTaskManager,
        scheduledTaskManager: ScheduledTaskManager,
        completedTaskManager: CompletedTaskManager,
        skippedTaskManager: SkippedTaskManager,
        completionTransaction: any CompletionTransactionRepository,
        skipTransaction: any SkipTransactionRepository,
        schedulingService: SchedulingService = SchedulingService(),
        calendar: Calendar = .current
    ) {
        self.roomTaskManager = roomTaskManager
        self.scheduledTaskManager = scheduledTaskManager
        self.completedTaskManager = completedTaskManager
        self.skippedTaskManager = skippedTaskManager
        self.completionTransaction = completionTransaction
        self.skipTransaction = skipTransaction
        self.schedulingService = schedulingService
        self.calendar = calendar
    }

    // MARK: - Methods

    func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
        schedulingService.backlogOccurrences(in: scheduledTasks)
    }

    func activeBacklogOccurrences(in scheduledTasks: [ScheduledTask], asOf date: Date) -> [ScheduledTask] {
        schedulingService.activeBacklogOccurrences(in: scheduledTasks, asOf: date, calendar: calendar)
    }

    func ensureCurrent(today: Date, dailyLimit: Int) throws {
        let planner = SchedulingFreshnessPlanner(scheduler: schedulingService)
        let horizon = schedulingService.makeHorizon(today: today, calendar: calendar)
        guard let endExclusive = calendar.date(byAdding: .day, value: 1, to: horizon.endDate) else {
            throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
        }
        let planned = try scheduledTaskManager.fetchPlanned(before: endExclusive)
        switch try planner.action(today: today, occurrences: planned, calendar: calendar) {
        case .none:
            if try roomTaskManager.fetchAll().contains(where: {
                if case .timesPerMonth = $0.frequency.canonicalized { return true }
                return false
            }) {
                try refresh(today: today, dailyLimit: dailyLimit)
            }
        case .refresh:
            try refresh(today: today, dailyLimit: dailyLimit)
        case let .endDay(yesterday):
            try endDay(endedAt: yesterday, dailyLimit: dailyLimit)
        }
    }

    @discardableResult
    func refresh(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
        let mutation = schedulingService.makeMutation(
            input: SchedulingInput(
                tasks: try roomTaskManager.fetchAll(),
                scheduledTasks: try scheduledTaskManager.fetchAll(),
                completedTasks: try completedTaskManager.fetchAll(),
                skippedTasks: try skippedTaskManager.fetchAll(),
                today: today,
                dailyLimit: dailyLimit,
                calendar: calendar
            )
        )

        try scheduledTaskManager.apply(mutation)

        return mutation
    }

    @discardableResult
    func replan(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
        let input = SchedulingInput(
            tasks: try roomTaskManager.fetchAll(), scheduledTasks: try scheduledTaskManager.fetchAll(),
            completedTasks: try completedTaskManager.fetchAll(), skippedTasks: try skippedTaskManager.fetchAll(),
            today: today, dailyLimit: dailyLimit, calendar: calendar
        )
        let mutation = schedulingService.makeReplanMutation(input: input)
        try scheduledTaskManager.apply(mutation)
        return mutation
    }

    func complete(
        scheduledTaskId: UUID,
        completedAt: Date,
        measuredDuration: Int? = nil
    ) throws {
        guard var scheduledTask = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard scheduledTask.status == .planned else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotPlanned
        }
        guard let task = try roomTaskManager.fetchAll().first(where: { $0.id == scheduledTask.taskId }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        guard let room = try roomTaskManager.fetchRoom(for: task.roomId) else {
            throw CleaningScheduleCoordinatorError.roomNotFound
        }
        guard try !completedTaskManager.fetchAll().contains(where: { $0.scheduledTaskId == scheduledTask.id }) else {
            throw CleaningScheduleCoordinatorError.duplicateCompletionHistory
        }

        scheduledTask.status = .completed
        scheduledTask.updatedAt = completedAt
        try completionTransaction.apply(
            schedule: ScheduleMutation(occurrencesToUpdate: [scheduledTask]),
            inserting: CompletedTask(
                taskId: scheduledTask.taskId,
                roomId: room.id,
                roomName: room.name,
                taskName: task.name,
                scheduledTaskId: scheduledTask.id,
                completedAt: completedAt,
                measuredDuration: measuredDuration
            ),
            deleting: nil
        )
    }

    @discardableResult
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
        guard let completedTask = try completedTaskManager.fetchAll().first(where: {
            $0.scheduledTaskId == scheduledTaskId
        }) else {
            throw CleaningScheduleCoordinatorError.completedTaskHistoryNotFound
        }

        return try restore(scheduledTask, deleting: completedTask, at: uncompletedAt, dailyLimit: dailyLimit)
    }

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
            mutation = schedulingService.makeMutation(input: SchedulingInput(
                tasks: try roomTaskManager.fetchAll(),
                scheduledTasks: occurrences,
                completedTasks: try completedTaskManager.fetchAll().filter { $0.id != completedTask.id },
                skippedTasks: try skippedTaskManager.fetchAll(),
                today: date,
                dailyLimit: dailyLimit,
                calendar: calendar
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

    @discardableResult
    func skip(
        scheduledTaskId: UUID,
        skippedAt: Date,
        dailyLimit: Int
    ) throws -> ScheduleMutation {
        guard var scheduledTask = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard scheduledTask.status == .planned else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotPlanned
        }
        let skipHistory = try skippedTaskManager.fetchAll()
        guard !skipHistory.contains(where: { $0.scheduledTaskId == scheduledTaskId }) else {
            throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
        }
        guard let task = try roomTaskManager.fetchAll().first(where: { $0.id == scheduledTask.taskId }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        let lastExcludedDay = max(
            calendar.startOfDay(for: skippedAt),
            calendar.startOfDay(for: scheduledTask.scheduledDate)
        )
        guard let successorStart = calendar.date(
            byAdding: .day,
            value: 1,
            to: lastExcludedDay
        ) else {
            throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
        }

        scheduledTask.status = .skipped
        scheduledTask.updatedAt = skippedAt
        let skippedTask = SkippedTask(
            taskId: scheduledTask.taskId,
            scheduledTaskId: scheduledTask.id,
            originalDate: scheduledTask.originalScheduledDate,
            skippedAt: skippedAt
        )
        let originalOccurrences = try scheduledTaskManager.fetchAll()
        guard schedulingService.hasValidChain(for: scheduledTask.taskId, in: originalOccurrences) else {
            throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
        }
        let occurrences = originalOccurrences.map {
            $0.id == scheduledTaskId ? scheduledTask : $0
        }
        let mutation = schedulingService.makeSkipSuccessorMutation(
            task: task,
            skippedOccurrence: scheduledTask,
            createdAt: skippedAt,
            input: SchedulingInput(
                tasks: try roomTaskManager.fetchAll(),
                scheduledTasks: occurrences,
                completedTasks: try completedTaskManager.fetchAll(),
                skippedTasks: skipHistory,
                today: successorStart,
                dailyLimit: dailyLimit,
                calendar: calendar
            )
        )
        try skipTransaction.apply(
            schedule: ScheduleMutation(
                occurrencesToCreate: mutation.occurrencesToCreate,
                occurrencesToUpdate: [scheduledTask] + mutation.occurrencesToUpdate
            ),
            history: .insert(skippedTask)
        )

        return mutation
    }

    func undoSkip(scheduledTaskId: UUID, restoredAt: Date) throws {
        guard var scheduledTask = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard scheduledTask.status == .skipped else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotSkipped
        }
        let matchingHistory = try skippedTaskManager.fetchAll().filter { $0.scheduledTaskId == scheduledTaskId }
        guard let skippedTask = matchingHistory.first else {
            throw CleaningScheduleCoordinatorError.skippedTaskHistoryNotFound
        }
        guard matchingHistory.count == 1,
              skippedTask.taskId == scheduledTask.taskId,
              skippedTask.originalDate == scheduledTask.originalScheduledDate else {
            throw CleaningScheduleCoordinatorError.inconsistentSkipHistory
        }

        let allOccurrences = try scheduledTaskManager.fetchAll()
        guard schedulingService.hasValidChain(for: scheduledTask.taskId, in: allOccurrences) else {
            throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
        }
        let successorsBySource = Dictionary(grouping: allOccurrences.filter {
            $0.status != .cancelled && $0.sourceOccurrenceId != nil
        }, by: \.sourceOccurrenceId)
        var sourceID = scheduledTaskId
        var visited = Set<UUID>()
        var successors: [ScheduledTask] = []
        while let children = successorsBySource[sourceID], !children.isEmpty {
            guard visited.insert(sourceID).inserted, children.count == 1,
                  var successor = children.first, successor.taskId == scheduledTask.taskId else {
                throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
            }
            guard successor.status == .planned || successor.status == .postponed else {
                throw CleaningScheduleCoordinatorError.skipSuccessorAlreadyHandled
            }
            sourceID = successor.id
            successor.status = .cancelled
            successor.updatedAt = restoredAt
            successors.append(successor)
        }
        guard !visited.contains(sourceID) else {
            throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
        }
        scheduledTask.status = .planned
        scheduledTask.updatedAt = restoredAt
        try skipTransaction.apply(
            schedule: ScheduleMutation(occurrencesToUpdate: [scheduledTask] + successors),
            history: .delete(skippedTask)
        )
    }

    @discardableResult
    func endDay(endedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
        let endDate = calendar.startOfDay(for: endedAt)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: endDate) else {
            throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
        }
        let allOccurrences = try scheduledTaskManager.fetchAll()
        let incompleteOccurrences = allOccurrences.filter {
            $0.status == .planned && calendar.startOfDay(for: $0.scheduledDate) <= endDate
        }.map { occurrence in
            var updated = occurrence
            updated.status = .postponed
            updated.updatedAt = endedAt
            return updated
        }
        let updatesByID = Dictionary(incompleteOccurrences.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let mutation = schedulingService.makeMutation(input: SchedulingInput(
            tasks: try roomTaskManager.fetchAll(),
            scheduledTasks: allOccurrences.map { updatesByID[$0.id] ?? $0 },
            completedTasks: try completedTaskManager.fetchAll(),
            skippedTasks: try skippedTaskManager.fetchAll(),
            today: tomorrow,
            dailyLimit: dailyLimit,
            calendar: calendar
        ))
        try scheduledTaskManager.apply(ScheduleMutation(
            occurrencesToCreate: mutation.occurrencesToCreate,
            occurrencesToUpdate: incompleteOccurrences + mutation.occurrencesToUpdate
        ))
        return mutation
    }
}

// MARK: - Rescheduling

extension CleaningScheduleCoordinator {
    func reschedule(
        scheduledTaskId: UUID,
        for scheduledDate: Date,
        rescheduledAt: Date,
        dailyLimit: Int
    ) throws {
        guard var scheduledTask = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard scheduledTask.status == .planned else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotPlanned
        }

        let targetDate = calendar.startOfDay(for: scheduledDate)
        guard targetDate != calendar.startOfDay(for: scheduledTask.scheduledDate) else {
            throw CleaningScheduleCoordinatorError.rescheduleDateMatchesOriginalDate
        }

        let tasks = try roomTaskManager.fetchAll()
        guard let task = tasks.first(where: { $0.id == scheduledTask.taskId }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        let occurrences = try scheduledTaskManager.fetchAll()
        guard schedulingService.hasValidChain(for: task.id, in: occurrences) else {
            throw CleaningScheduleCoordinatorError.invalidOccurrenceChain
        }
        try schedulingService.validateReschedule(
            task: task, targetDate: targetDate,
            input: SchedulingInput(
                tasks: tasks, scheduledTasks: occurrences, completedTasks: try completedTaskManager.fetchAll(),
                skippedTasks: [], today: rescheduledAt, dailyLimit: dailyLimit, calendar: calendar
            )
        )

        scheduledTask.status = .postponed
        scheduledTask.updatedAt = rescheduledAt
        try scheduledTaskManager.apply(ScheduleMutation(
            occurrencesToCreate: [ScheduledTask(
                taskId: scheduledTask.taskId,
                scheduledDate: targetDate,
                originalScheduledDate: scheduledTask.originalScheduledDate,
                sourceOccurrenceId: scheduledTask.id,
                createdAt: rescheduledAt,
                updatedAt: rescheduledAt
            )],
            occurrencesToUpdate: [scheduledTask]
        ))
    }

    func undoReschedule(scheduledTaskId: UUID, restoredAt: Date) throws {
        guard var scheduledTask = try scheduledTaskManager.fetchSingle(for: scheduledTaskId) else {
            throw CleaningScheduleCoordinatorError.scheduledTaskNotFound
        }
        guard scheduledTask.status == .postponed else {
            throw CleaningScheduleCoordinatorError.scheduledTaskIsNotPlanned
        }
        guard var successor = try scheduledTaskManager.fetchAll().first(where: {
            $0.sourceOccurrenceId == scheduledTaskId && $0.status == .planned
        }) else {
            throw CleaningScheduleCoordinatorError.rescheduleSuccessorNotFound
        }

        scheduledTask.status = .planned
        scheduledTask.updatedAt = restoredAt
        successor.status = .cancelled
        successor.updatedAt = restoredAt
        try scheduledTaskManager.apply(ScheduleMutation(occurrencesToUpdate: [scheduledTask, successor]))
    }

}
