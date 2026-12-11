import Foundation
import OSLog

// MARK: - SchedulingService

@MainActor
final class SchedulingService {
    // MARK: - Properties

    private let occurrenceAnalyzer: SchedulingOccurrenceAnalyzer
    private let candidateGenerator: SchedulingCandidateGenerator
    private let candidateAllocator: SchedulingCandidateAllocator
    private let recurrenceCalculator: SchedulingRecurrenceCalculator
    private let skipHistoryIntegrityAnalyzer: SkipHistoryIntegrityAnalyzer
    private let logger = Logger(subsystem: "com.jakubkociucki.cleaningapp", category: "Scheduling")

    // MARK: - Init

    init(
        occurrenceAnalyzer: SchedulingOccurrenceAnalyzer = SchedulingOccurrenceAnalyzer(),
        candidateGenerator: SchedulingCandidateGenerator = SchedulingCandidateGenerator(),
        candidateAllocator: SchedulingCandidateAllocator = SchedulingCandidateAllocator(),
        recurrenceCalculator: SchedulingRecurrenceCalculator = SchedulingRecurrenceCalculator(),
        skipHistoryIntegrityAnalyzer: SkipHistoryIntegrityAnalyzer = SkipHistoryIntegrityAnalyzer()
    ) {
        self.occurrenceAnalyzer = occurrenceAnalyzer
        self.candidateGenerator = candidateGenerator
        self.candidateAllocator = candidateAllocator
        self.recurrenceCalculator = recurrenceCalculator
        self.skipHistoryIntegrityAnalyzer = skipHistoryIntegrityAnalyzer
    }

    // MARK: - Methods

    func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
        occurrenceAnalyzer.backlogOccurrences(in: scheduledTasks)
    }

    func hasValidChain(for taskID: UUID, in scheduledTasks: [ScheduledTask]) -> Bool {
        occurrenceAnalyzer.hasValidChain(for: taskID, in: scheduledTasks)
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

    func makeMutation(input: SchedulingInput) -> ScheduleMutation {
        let inconsistentSkips = skipHistoryIntegrityAnalyzer.inconsistentOccurrenceIDs(
            occurrences: input.scheduledTasks,
            history: input.skippedTasks
        )
        if !inconsistentSkips.isEmpty {
            logger.error("Found inconsistent skip history for \(inconsistentSkips.count) scheduled occurrence(s)")
        }
        let missingSkipOccurrences = skipHistoryIntegrityAnalyzer.historyIDsWithMissingOccurrences(
            occurrences: input.scheduledTasks,
            history: input.skippedTasks
        )
        if !missingSkipOccurrences.isEmpty {
            logger.debug("Found \(missingSkipOccurrences.count) skip history record(s) without an occurrence")
        }
        let horizon = makeHorizon(today: input.today, calendar: input.calendar)
        let analysis = occurrenceAnalyzer.analyze(
            scheduledTasks: input.scheduledTasks,
            horizon: horizon
        )
        if !analysis.invalidTaskIDs.isEmpty {
            logger.error("Skipped scheduling for \(analysis.invalidTaskIDs.count) task(s) with invalid occurrence chains")
        }
        let urgentCandidates = candidateGenerator.makeUrgentCandidates(
            tasks: input.tasks,
            analysis: analysis,
            horizon: horizon,
            calendar: input.calendar
        )
        let regularCandidates = candidateGenerator.makeRegularCandidates(
            input: input,
            horizon: horizon,
            analysis: analysis,
            urgentCandidates: urgentCandidates,
            recurrenceCalculator: recurrenceCalculator
        )
        let allocation = candidateAllocator.allocate(
            candidates: urgentCandidates + regularCandidates,
            tasks: input.tasks,
            horizon: horizon,
            preservedOccurrences: analysis.preservedOccurrences,
            completedTasks: input.completedTasks,
            deferredOccurrences: input.deferredSources(after: horizon.endDate),
            dailyLimit: input.dailyLimit,
            calendar: input.calendar
        )
        let occurrencesByID = Dictionary(
            input.scheduledTasks.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        return ScheduleMutation(
            occurrencesToCreate: allocation.allocations.map {
                makePlannedOccurrence(
                    from: $0.candidate,
                    scheduledDate: $0.scheduledDate,
                    now: input.today
                )
            },
            occurrencesToUpdate: occurrenceUpdates(
                for: allocation.allocations + allocation.unplacedCandidates.map {
                    ScheduledCandidateAllocation(candidate: $0, scheduledDate: horizon.endDate)
                },
                occurrencesByID: occurrencesByID,
                now: input.today
            )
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
            horizon: horizon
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
