import Foundation

// MARK: - CleaningScheduleCoordinator

@MainActor
final class CleaningScheduleCoordinator {
    // MARK: - Properties

    private let roomTaskManager: RoomTaskManager
    private let scheduledTaskManager: ScheduledTaskManager
    private let completedTaskManager: CompletedTaskManager
    private let skippedTaskManager: SkippedTaskManager
    private let completionCoordinator: CompletionReconciliationCoordinator
    private let skipTransaction: SkipTransactionManager
    private let schedulingService: SchedulingService
    private let completionLoader: SchedulingCompletionLoader
    private let calendar: Calendar

    // MARK: - Init

    init(
        roomTaskManager: RoomTaskManager,
        scheduledTaskManager: ScheduledTaskManager,
        completedTaskManager: CompletedTaskManager,
        skippedTaskManager: SkippedTaskManager,
        completionCoordinator: CompletionReconciliationCoordinator,
        skipTransaction: SkipTransactionManager,
        schedulingService: SchedulingService = SchedulingService(),
        recurrenceCalculator: any SchedulingRecurrenceRuleProviding = SchedulingRecurrenceCalculator(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.roomTaskManager = roomTaskManager
        self.scheduledTaskManager = scheduledTaskManager
        self.completedTaskManager = completedTaskManager
        self.skippedTaskManager = skippedTaskManager
        self.completionCoordinator = completionCoordinator
        self.skipTransaction = skipTransaction
        self.schedulingService = schedulingService
        completionLoader = SchedulingCompletionLoader(completed: completedTaskManager, scheduler: schedulingService,
                                                      recurrenceCalculator: recurrenceCalculator)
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
        let mutation = makeRefreshMutation(input: try planningInput(today: today, dailyLimit: dailyLimit))
        try scheduledTaskManager.apply(mutation)
        return mutation
    }

    private func makeRefreshMutation(input: SchedulingInput) -> ScheduleMutation {
        schedulingService.makeMutation(input: input, excludingDay: SchedulingFreshnessPlanner.protectedDay(in: input))
    }

    func makeReplanMutation(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
        try schedulingService.makeReplanMutation(input: planningInput(today: today, dailyLimit: dailyLimit))
    }

    private func planningInput(today: Date, dailyLimit: Int) throws -> SchedulingInput {
        let tasks = try roomTaskManager.fetchAll()
        let occurrences = try scheduledTaskManager.fetchAll()
        return SchedulingInput(
            tasks: tasks, scheduledTasks: occurrences,
            completedTasks: try completionLoader.load(tasks: tasks, occurrences: occurrences,
                                                       today: today, calendar: calendar),
            skippedTasks: try skippedTaskManager.fetchAll(),
            today: today, dailyLimit: dailyLimit, calendar: calendar,
            freshStartDate: try schedulingService.fetchFreshStartDate()
        )
    }

    func shouldOfferFreshStart(lastActiveAt: Date?, today: Date, dailyLimit: Int) throws -> Bool {
        guard let lastActiveAt,
              let returnDate = calendar.date(byAdding: .day, value: 14, to: lastActiveAt),
              today >= returnDate else { return false }
        return try schedulingService.hasMissedWork(input: freshStartInput(
            today: today, dailyLimit: dailyLimit, freshStartDate: schedulingService.fetchFreshStartDate()
        ))
    }

    func makeFreshStartMutation(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
        try schedulingService.makeFreshStartMutation(input: freshStartInput(
            today: today, dailyLimit: dailyLimit, freshStartDate: today
        ))
    }

    private func freshStartInput(today: Date, dailyLimit: Int, freshStartDate: Date?) throws -> SchedulingInput {
        SchedulingInput(
            tasks: try roomTaskManager.fetchAll(), scheduledTasks: try scheduledTaskManager.fetchAll(),
            completedTasks: try completedTaskManager.fetchAll(), skippedTasks: try skippedTaskManager.fetchAll(),
            today: today, dailyLimit: dailyLimit, calendar: calendar, freshStartDate: freshStartDate
        )
    }

    func complete(scheduledTaskId: UUID, completedAt: Date, recordedAt: Date,
                  measuredDuration: Int? = nil) throws {
        try completionCoordinator.complete(scheduledTaskId: scheduledTaskId, completedAt: completedAt,
                                           recordedAt: recordedAt, measuredDuration: measuredDuration)
    }

    @discardableResult
    func uncomplete(scheduledTaskId: UUID, uncompletedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
        try completionCoordinator.uncomplete(scheduledTaskId: scheduledTaskId, uncompletedAt: uncompletedAt,
                                             dailyLimit: dailyLimit)
    }

    func undoCompletion(id: UUID, historyOnlyCompletionID: UUID?, undoneAt: Date, dailyLimit: Int) throws {
        try completionCoordinator.undo(id: id, historyOnlyCompletionID: historyOnlyCompletionID,
                                       undoneAt: undoneAt, dailyLimit: dailyLimit)
    }

    func deleteCompletion(_ item: CompletedTask, deletedAt: Date, dailyLimit: Int) throws {
        try completionCoordinator.deleteCompletion(item, deletedAt: deletedAt, dailyLimit: dailyLimit)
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
        let successorHorizon = schedulingService.makeHorizon(today: successorStart, calendar: calendar)
        let successorCompletions: [CompletedTask]
        if let end = calendar.date(byAdding: .day, value: 1, to: successorHorizon.endDate) {
            successorCompletions = try completedTaskManager.fetchAll(from: successorHorizon.startDate, until: end)
        } else {
            successorCompletions = try completedTaskManager.fetchAll()
        }
        let mutation = schedulingService.makeSkipSuccessorMutation(
            task: task,
            skippedOccurrence: scheduledTask,
            createdAt: skippedAt,
            input: SchedulingInput(
                tasks: try roomTaskManager.fetchAll(),
                scheduledTasks: occurrences,
                completedTasks: successorCompletions,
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
        let tasks = try roomTaskManager.fetchAll()
        let revisedOccurrences = allOccurrences.map { updatesByID[$0.id] ?? $0 }
        let mutation = makeRefreshMutation(input: SchedulingInput(
            tasks: tasks,
            scheduledTasks: revisedOccurrences,
            completedTasks: try completionLoader.load(tasks: tasks, occurrences: revisedOccurrences,
                                                       today: tomorrow, calendar: calendar),
            skippedTasks: try skippedTaskManager.fetchAll(),
            today: tomorrow,
            dailyLimit: dailyLimit,
            calendar: calendar,
            freshStartDate: try schedulingService.fetchFreshStartDate()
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
    func moveToTomorrow(scheduledTaskId: UUID, at date: Date, dailyLimit: Int) throws {
        guard let tomorrow = calendar.dateInterval(of: .day, for: date)?.end else {
            throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
        }
        try reschedule(scheduledTaskId: scheduledTaskId, for: tomorrow, rescheduledAt: date, dailyLimit: dailyLimit)
    }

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
        let completions: [CompletedTask]
        if let targetEnd = calendar.date(byAdding: .day, value: 1, to: targetDate) {
            let completedIDs = occurrences.filter {
                $0.status == .completed && $0.scheduledDate >= targetDate && $0.scheduledDate < targetEnd
            }.map(\.id)
            completions = try completedTaskManager.fetchForSchedule(
                from: targetDate, until: targetEnd, occurrenceIDs: completedIDs
            )
        } else {
            completions = try completedTaskManager.fetchAll()
        }
        try schedulingService.validateReschedule(
            task: task, targetDate: targetDate,
            input: SchedulingInput(
                tasks: tasks, scheduledTasks: occurrences, completedTasks: completions,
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

#if DEV || MOCK
// MARK: - Schedule Simulation

extension CleaningScheduleCoordinator {
    func simulateAbsence(today: Date, dailyLimit: Int) throws -> Date? {
        let day = calendar.startOfDay(for: today)
        guard let lastActiveAt = calendar.date(byAdding: .day, value: -21, to: day) else {
            throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
        }
        let input = try freshStartInput(
            today: today, dailyLimit: dailyLimit, freshStartDate: schedulingService.fetchFreshStartDate()
        )
        if schedulingService.hasMissedWork(input: input) { return lastActiveAt }

        let occupied = Dictionary(grouping: input.scheduledTasks.filter { $0.status != .cancelled }, by: \.taskId)
        let completions = Dictionary(grouping: input.completedTasks, by: \.taskId)
        let pastDays = (1 ... 21).compactMap { calendar.date(byAdding: .day, value: -$0, to: day) }
        let overdue = input.tasks.lazy.compactMap { task -> ScheduledTask? in
            let scheduled = (occupied[task.id] ?? []).map(\.scheduledDate)
            let completed = (completions[task.id] ?? []).map(\.completedAt)
            let usedDays = Set((scheduled + completed).map(self.calendar.startOfDay(for:)))
            guard let date = pastDays.first(where: { !usedDays.contains($0) }) else { return nil }
            return ScheduledTask(taskId: task.id, scheduledDate: date, createdAt: date, updatedAt: date)
        }
        let occurrences = Array(overdue.prefix(5))
        guard !occurrences.isEmpty else { return nil }
        try scheduledTaskManager.apply(ScheduleMutation(occurrencesToCreate: occurrences))
        return lastActiveAt
    }
}
#endif
