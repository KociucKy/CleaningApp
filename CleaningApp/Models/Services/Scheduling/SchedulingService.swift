import Foundation
import LogKit

// MARK: - SchedulingService

@MainActor
final class SchedulingService {
    // MARK: - Properties

    private let occurrenceAnalyzer: SchedulingOccurrenceAnalyzer
    private let candidateGenerator: SchedulingCandidateGenerator
    private let candidateAllocator: SchedulingCandidateAllocator
    private let recurrenceCalculator: SchedulingRecurrenceCalculator
    private let skipHistoryIntegrityAnalyzer: SkipHistoryIntegrityAnalyzer
    private let monthlyRecoveryPlanner: SchedulingMonthlyRecoveryPlanner
    private let logManager: LogManager
    private let loadFreshStartDate: @MainActor () throws -> Date?

    // MARK: - Init

    init(
        occurrenceAnalyzer: SchedulingOccurrenceAnalyzer = SchedulingOccurrenceAnalyzer(),
        candidateGenerator: SchedulingCandidateGenerator = SchedulingCandidateGenerator(),
        candidateAllocator: SchedulingCandidateAllocator = SchedulingCandidateAllocator(),
        recurrenceCalculator: SchedulingRecurrenceCalculator = SchedulingRecurrenceCalculator(),
        monthlyRecoveryPlanner: SchedulingMonthlyRecoveryPlanner = SchedulingMonthlyRecoveryPlanner(
            monthlyPlanner: SchedulingMonthlyQuotaPlanner()
        ),
        skipHistoryIntegrityAnalyzer: SkipHistoryIntegrityAnalyzer = SkipHistoryIntegrityAnalyzer(),
        logManager: LogManager = LogManager(services: [ConsoleService()]),
        loadFreshStartDate: @escaping @MainActor () throws -> Date? = { nil }
    ) {
        self.occurrenceAnalyzer = occurrenceAnalyzer
        self.candidateGenerator = candidateGenerator
        self.candidateAllocator = candidateAllocator
        self.recurrenceCalculator = recurrenceCalculator
        self.monthlyRecoveryPlanner = monthlyRecoveryPlanner
        self.skipHistoryIntegrityAnalyzer = skipHistoryIntegrityAnalyzer
        self.logManager = logManager
        self.loadFreshStartDate = loadFreshStartDate
    }

    // MARK: - Methods

    func fetchFreshStartDate() throws -> Date? {
        try loadFreshStartDate()
    }

    func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
        occurrenceAnalyzer.backlogOccurrences(in: scheduledTasks)
    }

    func activeBacklogOccurrences(in scheduledTasks: [ScheduledTask], asOf date: Date, calendar: Calendar)
        -> [ScheduledTask] {
        let day = calendar.startOfDay(for: date)
        return backlogOccurrences(in: scheduledTasks).filter {
            calendar.startOfDay(for: $0.scheduledDate) <= day
        }
    }

    func hasValidChain(for taskID: UUID, in scheduledTasks: [ScheduledTask]) -> Bool {
        occurrenceAnalyzer.hasValidChain(for: taskID, in: scheduledTasks)
    }

    /// Validates a proposed move without changing or saving the schedule.
    ///
    /// `input` must include planned and completed occurrences scheduled on the target day, task records for those
    /// planned occurrences, completions on that day, and completion records linked to those completed occurrences.
    /// A linked completion occupies its actual completion day; a completed occurrence without linked history
    /// occupies its scheduled day.
    ///
    /// Throws `CleaningScheduleCoordinatorError` if the day is in the past, the task already occupies it,
    /// a planned occurrence's task is missing, or the allocator cannot place the task under its capacity rules.
    /// The allocator uses planned durations for load and completion records to prevent duplicate tasks.
    func validateReschedule(task: RoomTask, targetDate: Date, input: SchedulingInput) throws {
        let day = input.calendar.startOfDay(for: targetDate)
        guard day >= input.calendar.startOfDay(for: input.today) else {
            throw CleaningScheduleCoordinatorError.rescheduleDateInPast
        }
        let plannedOnDay = input.scheduledTasks.filter {
            $0.status == .planned && input.calendar.isDate($0.scheduledDate, inSameDayAs: day)
        }
        let completedOnDay = input.completedTasks.filter {
            input.calendar.isDate($0.completedAt, inSameDayAs: day)
        }
        let linkedCompletionIDs = Set(input.completedTasks.compactMap(\.scheduledTaskId))
        let unlinkedCompletedOnDay = input.scheduledTasks.contains {
            $0.taskId == task.id && $0.status == .completed && !linkedCompletionIDs.contains($0.id)
                && input.calendar.isDate($0.scheduledDate, inSameDayAs: day)
        }
        guard !plannedOnDay.contains(where: { $0.taskId == task.id }),
              !completedOnDay.contains(where: { $0.taskId == task.id }),
              !unlinkedCompletedOnDay else {
            throw CleaningScheduleCoordinatorError.rescheduleDuplicateTask
        }
        let knownTaskIDs = Set(input.tasks.map(\.id))
        guard plannedOnDay.allSatisfy({ knownTaskIDs.contains($0.taskId) }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        let horizon = SchedulingHorizon(startDate: day, endDate: day, days: [day])
        let candidate = SchedulingCandidate(task: task, kind: .regular, earliestDate: day)
        let allocation = candidateAllocator.allocate(
            candidates: [candidate], tasks: input.tasks, horizon: horizon,
            preservedOccurrences: plannedOnDay, completedTasks: completedOnDay,
            dailyLimit: input.dailyLimit, calendar: input.calendar
        )
        guard !allocation.allocations.isEmpty else {
            throw CleaningScheduleCoordinatorError.rescheduleDailyLimitExceeded
        }
    }

    func makeHorizon(today: Date, calendar: Calendar) -> SchedulingHorizon {
        let startDate = calendar.startOfDay(for: today)
        let weekday = calendar.component(.weekday, from: startDate)
        let daysUntilSunday = (8 - weekday) % 7
        let days = (0 ... daysUntilSunday).compactMap {
            calendar.date(byAdding: .day, value: $0, to: startDate)
        }
        let endDate = days.last ?? startDate

        return SchedulingHorizon(
            startDate: startDate,
            endDate: endDate,
            days: days
        )
    }

    func makeReplanMutation(input: SchedulingInput, taskIDs: Set<UUID>? = nil) -> ScheduleMutation {
        let horizon = makeHorizon(today: input.today, calendar: input.calendar)
        let analysis = occurrenceAnalyzer.analyze(
            scheduledTasks: input.scheduledTasks, horizon: horizon, calendar: input.calendar
        )
        let linkedIDs = Set(input.completedTasks.compactMap(\.scheduledTaskId))
        let cancellations = analysis.preservedOccurrences.compactMap { occurrence -> ScheduledTask? in
            guard occurrence.sourceOccurrenceId == nil, !linkedIDs.contains(occurrence.id),
                  !analysis.invalidTaskIDs.contains(occurrence.taskId),
                  taskIDs.map({ $0.contains(occurrence.taskId) }) ?? true else { return nil }
            var cancelled = occurrence
            cancelled.status = .cancelled
            cancelled.updatedAt = input.today
            return cancelled
        }
        return makeReplacementMutation(input: input, cancelling: cancellations)
    }

    func hasMissedWork(input: SchedulingInput) -> Bool {
        let today = input.calendar.startOfDay(for: input.today)
        if freshStartCancellations(input: input).contains(where: {
            $0.scheduledDate < today || input.calendar.startOfDay(for: $0.originalScheduledDate) < today
        }) {
            return true
        }
        let horizon = makeHorizon(today: input.today, calendar: input.calendar)
        let analysis = occurrenceAnalyzer.analyze(
            scheduledTasks: input.scheduledTasks, horizon: horizon, calendar: input.calendar
        )
        return !monthlyRecoveryPlanner.makeBacklogs(
            input: input, analysis: analysis, recurrenceCalculator: recurrenceCalculator
        ).isEmpty
    }

    func makeFreshStartMutation(input: SchedulingInput) -> ScheduleMutation {
        makeReplacementMutation(input: input, cancelling: freshStartCancellations(input: input))
    }

    private func freshStartCancellations(input: SchedulingInput) -> [ScheduledTask] {
        let taskIDs = Set(input.tasks.map(\.id))
        let byID = Dictionary(input.scheduledTasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let historyIDs = input.scheduledTasks.filter { $0.status == .completed || $0.status == .skipped }.map(\.id)
            + input.completedTasks.compactMap(\.scheduledTaskId) + input.skippedTasks.compactMap(\.scheduledTaskId)
        var protectedIDs = Set<UUID>()
        // Keep the source chain of recorded actions intact for history and undo.
        for id in historyIDs {
            var sourceID: UUID? = id
            while let next = sourceID, protectedIDs.insert(next).inserted {
                sourceID = byID[next]?.sourceOccurrenceId
            }
        }
        return input.scheduledTasks.compactMap { occurrence in
            guard taskIDs.contains(occurrence.taskId), !protectedIDs.contains(occurrence.id),
                  occurrence.status == .planned || occurrence.status == .postponed else { return nil }
            var cancelled = occurrence
            cancelled.status = .cancelled
            cancelled.updatedAt = input.today
            return cancelled
        }
    }

    private func makeReplacementMutation(input: SchedulingInput, cancelling cancellations: [ScheduledTask])
        -> ScheduleMutation {
        let cancelledByID = Dictionary(cancellations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let revised = input.replacingOccurrences(with: input.scheduledTasks.map { cancelledByID[$0.id] ?? $0 })
        let generated = makeMutation(input: revised)
        return ScheduleMutation(occurrencesToCreate: generated.occurrencesToCreate,
                                occurrencesToUpdate: cancellations + generated.occurrencesToUpdate)
    }

    func makeMutation(input: SchedulingInput, excludingDay: Date? = nil) -> ScheduleMutation {
        logSkipHistoryIssues(input: input)
        let horizon = makeHorizon(today: input.today, calendar: input.calendar)
        let analysis = occurrenceAnalyzer.analyze(
            scheduledTasks: input.scheduledTasks,
            horizon: horizon,
            calendar: input.calendar
        )
        if !analysis.invalidTaskIDs.isEmpty {
            logManager.trackEvent(eventName: "Scheduling_InvalidOccurrenceChains", type: .severe,
                                  parameters: ["count": analysis.invalidTaskIDs.count])
        }
        let recovered = monthlyRecoveryPlanner.makeBacklogs(
            input: input, analysis: analysis, recurrenceCalculator: recurrenceCalculator
        )
        let recoveryLinks = linkBacklogsToReservations(recovered, input: input)
        let planningInput = inputByAddingBacklogs(recovered, reservationLinks: recoveryLinks, to: input)
        let planningAnalysis = recovered.isEmpty ? analysis : occurrenceAnalyzer.analyze(
            scheduledTasks: planningInput.scheduledTasks, horizon: horizon, calendar: input.calendar
        )
        let initial = makeAllocation(input: planningInput, horizon: horizon, analysis: planningAnalysis,
                                     excludingDay: excludingDay)
        let backlogs = makeBacklogs(from: initial.unplacedCandidates, createdAt: input.today)
        let linkedReservations = linkBacklogsToReservations(backlogs, input: planningInput)
        let finalInput = inputByAddingBacklogs(backlogs, reservationLinks: linkedReservations, to: planningInput)
        let allocation: SchedulingAllocationResult
        if backlogs.isEmpty {
            allocation = initial
        } else {
            let updatedAnalysis = occurrenceAnalyzer.analyze(
                scheduledTasks: finalInput.scheduledTasks, horizon: horizon, calendar: input.calendar
            )
            allocation = makeAllocation(input: finalInput, horizon: horizon, analysis: updatedAnalysis,
                                        excludingDay: excludingDay)
        }
        return assembleMutation(
            input: finalInput, horizon: horizon, allocation: allocation,
            backlogs: recovered + backlogs, reservationUpdates: recoveryLinks + linkedReservations
        )
    }

    private func linkBacklogsToReservations(_ backlogs: [ScheduledTask], input: SchedulingInput) -> [ScheduledTask] {
        guard !backlogs.isEmpty else { return [] }
        var groups: [ReservationKey: [ScheduledTask]] = [:]
        for occurrence in input.scheduledTasks where occurrence.status == .planned
            && occurrence.sourceOccurrenceId == nil {
            guard let month = input.calendar.dateInterval(of: .month, for: occurrence.scheduledDate)?.start else {
                continue
            }
            groups[ReservationKey(taskID: occurrence.taskId, month: month), default: []].append(occurrence)
        }
        var reservations = groups.mapValues(AvailableReservations.init)
        return backlogs.compactMap { backlog in
            guard let month = input.calendar.dateInterval(of: .month, for: backlog.scheduledDate) else { return nil }
            let key = ReservationKey(taskID: backlog.taskId, month: month.start)
            let reservation = reservations[key]?.takeEarliestAvailableReservation(onOrAfter: backlog.scheduledDate)
            guard let reservation else { return nil }
            return ScheduledTask(
                id: reservation.id, taskId: reservation.taskId, scheduledDate: reservation.scheduledDate,
                originalScheduledDate: reservation.originalScheduledDate, status: reservation.status,
                sourceOccurrenceId: backlog.id, createdAt: reservation.createdAt, updatedAt: input.today
            )
        }
    }

    private func makeAllocation(
        input: SchedulingInput, horizon: SchedulingHorizon, analysis: SchedulingOccurrenceAnalysis,
        excludingDay: Date?
    ) -> SchedulingAllocationResult {
        let urgentCandidates = candidateGenerator.makeUrgentCandidates(
            tasks: input.tasks,
            analysis: analysis,
            horizon: horizon,
            calendar: input.calendar
        )
        let containsMonthlyTasks = input.tasks.contains {
            if case .monthlyQuota = recurrenceCalculator.rule(for: $0.frequency) { return true }
            return false
        }
        let urgentAllocations: [ScheduledCandidateAllocation]
        if containsMonthlyTasks && !urgentCandidates.isEmpty {
            urgentAllocations = candidateAllocator.allocate(
                candidates: urgentCandidates, tasks: input.tasks, horizon: horizon,
                preservedOccurrences: analysis.preservedOccurrences, completedTasks: input.completedTasks,
                deferredOccurrences: input.deferredSources(after: horizon.endDate),
                dailyLimit: input.dailyLimit, calendar: input.calendar, excludingDay: excludingDay
            ).allocations
        } else {
            urgentAllocations = []
        }
        let regularCandidates = candidateGenerator.makeRegularCandidates(
            input: input,
            horizon: horizon,
            analysis: analysis,
            urgentCandidates: urgentCandidates,
            monthlyUrgentAllocations: urgentAllocations,
            recurrenceCalculator: recurrenceCalculator
        )
        return candidateAllocator.allocate(
            candidates: urgentCandidates + regularCandidates,
            tasks: input.tasks,
            horizon: horizon,
            preservedOccurrences: analysis.preservedOccurrences,
            completedTasks: input.completedTasks,
            deferredOccurrences: input.deferredSources(after: horizon.endDate),
            dailyLimit: input.dailyLimit,
            calendar: input.calendar,
            excludingDay: excludingDay
        )
    }

    func makeSkipSuccessorMutation(
        task: RoomTask,
        skippedOccurrence: ScheduledTask,
        createdAt: Date,
        input: SchedulingInput
    ) -> ScheduleMutation {
        let horizon = makeHorizon(today: input.today, calendar: input.calendar)
        let analysis = occurrenceAnalyzer.analyze(
            scheduledTasks: input.scheduledTasks,
            horizon: horizon,
            calendar: input.calendar
        )
        guard !analysis.invalidTaskIDs.contains(task.id),
              !analysis.preservedOccurrences.contains(where: { $0.taskId == task.id }) else {
            return ScheduleMutation()
        }
        let candidate = SchedulingCandidate(
            task: task,
            kind: .backlog,
            earliestDate: horizon.startDate,
            originalScheduledDate: skippedOccurrence.originalScheduledDate,
            sourceOccurrenceId: skippedOccurrence.id
        )
        let allocation = candidateAllocator.allocate(
            candidates: [candidate],
            tasks: input.tasks,
            horizon: horizon,
            preservedOccurrences: analysis.preservedOccurrences,
            completedTasks: input.completedTasks,
            dailyLimit: input.dailyLimit,
            calendar: input.calendar
        )
        let occurrencesToCreate = allocation.allocations.map {
            makePlannedOccurrence(
                from: $0.candidate,
                scheduledDate: $0.scheduledDate,
                now: createdAt
            )
        } + allocation.unplacedCandidates.map {
            ScheduledTask(
                taskId: $0.task.id,
                scheduledDate: input.today,
                originalScheduledDate: $0.originalScheduledDate ?? input.today,
                status: .postponed,
                sourceOccurrenceId: $0.sourceOccurrenceId,
                createdAt: createdAt,
                updatedAt: createdAt
            )
        }

        return ScheduleMutation(occurrencesToCreate: occurrencesToCreate)
    }

    // MARK: - Private

    private func makePlannedOccurrence(
        from candidate: SchedulingCandidate,
        scheduledDate: Date,
        now: Date
    ) -> ScheduledTask {
        ScheduledTask(
            taskId: candidate.task.id,
            scheduledDate: scheduledDate,
            originalScheduledDate: candidate.originalScheduledDate ?? scheduledDate,
            sourceOccurrenceId: candidate.sourceOccurrenceId,
            createdAt: now,
            updatedAt: now
        )
    }

    private func occurrenceUpdates(
        for allocations: [ScheduledCandidateAllocation],
        occurrencesByID: [UUID: ScheduledTask],
        now: Date
    ) -> [ScheduledTask] {
        allocations.compactMap { allocation in
            guard let sourceOccurrenceID = allocation.candidate.sourceOccurrenceId,
                  var sourceOccurrence = occurrencesByID[sourceOccurrenceID],
                  sourceOccurrence.status != .postponed
            else {
                return nil
            }

            sourceOccurrence.status = .postponed
            sourceOccurrence.updatedAt = now
            return sourceOccurrence
        }
    }
}

private extension SchedulingService {
    private func logSkipHistoryIssues(input: SchedulingInput) {
        let inconsistentSkips = skipHistoryIntegrityAnalyzer.inconsistentOccurrenceIDs(
            occurrences: input.scheduledTasks,
            history: input.skippedTasks
        )
        if !inconsistentSkips.isEmpty {
            logManager.trackEvent(eventName: "Scheduling_InconsistentSkipHistory", type: .warning,
                                  parameters: ["count": inconsistentSkips.count])
        }
        let missingSkipOccurrences = skipHistoryIntegrityAnalyzer.historyIDsWithMissingOccurrences(
            occurrences: input.scheduledTasks,
            history: input.skippedTasks
        )
        if !missingSkipOccurrences.isEmpty {
            logManager.trackEvent(eventName: "Scheduling_MissingSkipOccurrences", type: .info,
                                  parameters: ["count": missingSkipOccurrences.count])
        }
    }

    private func inputByAddingBacklogs(
        _ backlogs: [ScheduledTask], reservationLinks: [ScheduledTask], to input: SchedulingInput
    ) -> SchedulingInput {
        let linksByID = Dictionary(reservationLinks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return input.replacingOccurrences(with: input.scheduledTasks.map { linksByID[$0.id] ?? $0 } + backlogs)
    }

    private func makeBacklogs(from candidates: [SchedulingCandidate], createdAt: Date) -> [ScheduledTask] {
        candidates.compactMap { candidate -> ScheduledTask? in
            guard let backlogDate = candidate.backlogDate, let originalDate = candidate.latestDate else { return nil }
            return ScheduledTask(taskId: candidate.task.id, scheduledDate: backlogDate,
                                 originalScheduledDate: originalDate, status: .postponed,
                                 createdAt: createdAt, updatedAt: createdAt)
        }
    }

    private func assembleMutation(
        input: SchedulingInput, horizon: SchedulingHorizon, allocation: SchedulingAllocationResult,
        backlogs: [ScheduledTask], reservationUpdates: [ScheduledTask]
    ) -> ScheduleMutation {
        let occurrencesByID = Dictionary(
            input.scheduledTasks.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let updates = reservationUpdates + occurrenceUpdates(
            for: allocation.allocations + allocation.unplacedCandidates.map {
                ScheduledCandidateAllocation(candidate: $0, scheduledDate: horizon.endDate)
            },
            occurrencesByID: occurrencesByID,
            now: input.today
        )
        let updatesByID = Dictionary(updates.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        return ScheduleMutation(
            occurrencesToCreate: backlogs + allocation.allocations.map {
                makePlannedOccurrence(
                    from: $0.candidate,
                    scheduledDate: $0.scheduledDate,
                    now: input.today
                )
            },
            occurrencesToUpdate: updatesByID.values.sorted { $0.id.uuidString < $1.id.uuidString }
        )
    }

    private struct ReservationKey: Hashable {
        let taskID: UUID
        let month: Date
    }

    private struct AvailableReservations {
        let occurrences: [ScheduledTask]
        var next: [Int]

        init(_ occurrences: [ScheduledTask]) {
            self.occurrences = occurrences.enumerated().sorted {
                $0.element.scheduledDate == $1.element.scheduledDate
                    ? $0.offset < $1.offset : $0.element.scheduledDate < $1.element.scheduledDate
            }.map(\.element)
            next = Array(0 ... occurrences.count)
        }

        mutating func takeEarliestAvailableReservation(onOrAfter date: Date) -> ScheduledTask? {
            var lower = 0
            var upper = occurrences.count
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                if occurrences[middle].scheduledDate < date { lower = middle + 1 } else { upper = middle }
            }
            var index = lower
            while next[index] != index { index = next[index] }
            var cursor = lower
            while next[cursor] != cursor {
                let following = next[cursor]
                next[cursor] = index
                cursor = following
            }
            guard index < occurrences.count else { return nil }
            next[index] = index + 1
            return occurrences[index]
        }
    }

}
