import Foundation

// MARK: - SchedulingCandidateGenerator

@MainActor
final class SchedulingCandidateGenerator {
    private let dayIntervalPlanner = SchedulingDayIntervalPlanner()
    private let monthlyQuotaPlanner = SchedulingMonthlyQuotaPlanner()
    // MARK: - Methods

    func makeUrgentCandidates(
        tasks: [RoomTask],
        analysis: SchedulingOccurrenceAnalysis,
        horizon: SchedulingHorizon,
        calendar: Calendar = .current
    ) -> [SchedulingCandidate] {
        let tasksByID = Dictionary(uniqueKeysWithValues: tasks.filter {
            !analysis.invalidTaskIDs.contains($0.id)
        }.map { ($0.id, $0) })
        let backlogCandidates = makeCandidates(
            from: boundedBacklogOccurrences(analysis.backlogOccurrences.filter {
                calendar.startOfDay(for: $0.scheduledDate) <= horizon.endDate
            }, horizon: horizon, calendar: calendar),
            tasksByID: tasksByID,
            kind: .backlog,
            earliestDate: horizon.startDate,
            calendar: calendar
        )
        let backlogTaskIDs = Set(backlogCandidates.map(\.task.id))
        let overdueOccurrences = analysis.overdueOccurrences.filter {
            !backlogTaskIDs.contains($0.taskId)
        }
        let overdueCandidates = makeCandidates(
            from: earliestOccurrencesByTask(overdueOccurrences),
            tasksByID: tasksByID,
            kind: .overdue,
            earliestDate: horizon.startDate,
            calendar: calendar
        )

        return backlogCandidates + overdueCandidates
    }

    func makeRegularCandidates(
        input: SchedulingInput,
        horizon: SchedulingHorizon,
        analysis: SchedulingOccurrenceAnalysis,
        urgentCandidates: [SchedulingCandidate],
        monthlyUrgentAllocations: [ScheduledCandidateAllocation] = [],
        recurrenceCalculator: SchedulingRecurrenceCalculator
    ) -> [SchedulingCandidate] {
        let deferredSources = input.deferredSources(after: horizon.endDate)
        let scheduledByTask = Dictionary(grouping: input.scheduledTasks, by: \.taskId)
        let completedByTask = Dictionary(grouping: input.completedTasks, by: \.taskId)
        let skippedByTask = Dictionary(grouping: input.skippedTasks, by: \.taskId)
        let deferredByTask = Dictionary(grouping: deferredSources, by: \.taskId)
        let preservedByTask = Dictionary(grouping: analysis.preservedOccurrences, by: \.taskId)
        let backlogByTask = Dictionary(grouping: analysis.backlogOccurrences, by: \.taskId)
        let urgentByTask = Dictionary(grouping: urgentCandidates, by: \.task.id)
        let urgentAllocationsByTask = Dictionary(grouping: monthlyUrgentAllocations, by: \.candidate.task.id)
        return input.tasks
            .filter { !analysis.invalidTaskIDs.contains($0.id) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .flatMap { task -> [SchedulingCandidate] in
                let taskInput = SchedulingInput(
                    tasks: [task], scheduledTasks: scheduledByTask[task.id] ?? [],
                    completedTasks: completedByTask[task.id] ?? [], skippedTasks: skippedByTask[task.id] ?? [],
                    today: input.today, dailyLimit: input.dailyLimit, calendar: input.calendar,
                    freshStartDate: input.freshStartDate
                )
                let taskDeferred = deferredByTask[task.id] ?? []
                let taskPreserved = preservedByTask[task.id] ?? []
                let taskUrgent = urgentByTask[task.id] ?? []
                let activationDate = max(
                    horizon.startDate,
                    input.calendar.startOfDay(for: task.createdAt)
                )
                guard activationDate <= horizon.endDate else {
                    return []
                }

                if case let .intervalDays(interval) = recurrenceCalculator.rule(for: task.frequency), interval > 1 {
                    return dayIntervalPlanner.makeCandidates(
                        for: task, interval: interval, input: taskInput, horizon: horizon,
                        urgentCandidates: taskUrgent, deferredSources: taskDeferred
                    )
                }

                if case let .monthlyQuota(quota) = recurrenceCalculator.rule(for: task.frequency) {
                    return monthlyQuotaPlanner.makeCandidates(
                        for: task, quota: quota, context: SchedulingMonthlyQuotaContext(
                            input: taskInput, horizon: horizon, preservedOccurrences: taskPreserved,
                            backlogOccurrences: backlogByTask[task.id] ?? [], deferredSources: taskDeferred,
                            urgentCandidates: taskUrgent,
                            urgentAllocations: urgentAllocationsByTask[task.id] ?? [],
                            recurrenceCalculator: recurrenceCalculator
                        )
                    )
                }

                guard let demand = regularDemand(
                    for: task,
                    activationDate: activationDate,
                    horizon: horizon,
                    input: taskInput,
                    deferredSources: taskDeferred,
                    recurrenceCalculator: recurrenceCalculator
                ) else { return [] }
                let fulfilledCount = fulfilledCount(
                    for: task.id,
                    fulfillmentStartDate: demand.fulfillmentStartDate,
                    horizon: horizon,
                    completedTasks: taskInput.completedTasks,
                    deferredSources: taskDeferred,
                    preservedOccurrences: taskPreserved,
                    urgentCandidates: taskUrgent,
                    calendar: input.calendar
                )
                let candidateCount = max(0, demand.targetCount - fulfilledCount)

                return (0 ..< candidateCount).map { _ in
                    SchedulingCandidate(
                        task: task,
                        kind: .regular,
                        earliestDate: activationDate,
                        preferredDate: demand.preferredDate
                    )
                }
            }
    }

    // MARK: - Private

    private func boundedBacklogOccurrences(_ occurrences: [ScheduledTask], horizon: SchedulingHorizon,
                                           calendar: Calendar) -> [ScheduledTask] {
        var counts: [UUID: [Date: Int]] = [:]
        return occurrences.sorted {
            if $0.originalScheduledDate != $1.originalScheduledDate {
                return $0.originalScheduledDate < $1.originalScheduledDate
            }
            return $0.id.uuidString < $1.id.uuidString
        }.filter { occurrence in
            let firstDay = max(horizon.startDate, calendar.startOfDay(for: occurrence.scheduledDate))
            let slots = horizon.days.filter { $0 >= firstDay }.count
            let count = counts[occurrence.taskId, default: [:]][firstDay, default: 0]
            guard count < slots else { return false }
            counts[occurrence.taskId, default: [:]][firstDay] = count + 1
            return true
        }
    }

    private func earliestOccurrencesByTask(
        _ occurrences: [ScheduledTask]
    ) -> [ScheduledTask] {
        let earliestByTask = occurrences.reduce(into: [UUID: ScheduledTask]()) { result, occurrence in
            guard let existing = result[occurrence.taskId] else {
                result[occurrence.taskId] = occurrence
                return
            }

            if occurrence.originalScheduledDate < existing.originalScheduledDate {
                result[occurrence.taskId] = occurrence
            }
        }

        return earliestByTask.values.sorted {
            if $0.originalScheduledDate != $1.originalScheduledDate {
                return $0.originalScheduledDate < $1.originalScheduledDate
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private func makeCandidates(
        from occurrences: [ScheduledTask],
        tasksByID: [UUID: RoomTask],
        kind: SchedulingCandidateKind,
        earliestDate: Date,
        calendar: Calendar
    ) -> [SchedulingCandidate] {
        occurrences.compactMap { occurrence in
            guard let task = tasksByID[occurrence.taskId] else {
                return nil
            }

            return SchedulingCandidate(
                id: occurrence.id,
                task: task,
                kind: kind,
                earliestDate: max(earliestDate, calendar.startOfDay(for: occurrence.scheduledDate)),
                originalScheduledDate: occurrence.originalScheduledDate,
                sourceOccurrenceId: occurrence.id
            )
        }
    }

    private func regularDemand(
        for task: RoomTask,
        activationDate: Date,
        horizon: SchedulingHorizon,
        input: SchedulingInput,
        deferredSources: [ScheduledTask],
        recurrenceCalculator: SchedulingRecurrenceCalculator
    ) -> (targetCount: Int, fulfillmentStartDate: Date, preferredDate: Date?)? {
        let calendar = input.calendar
        switch recurrenceCalculator.rule(for: task.frequency) {
        case .intervalDays(1):
            let targetCount = calendar.dateComponents(
                [.day],
                from: activationDate,
                to: horizon.endDate
            ).day.map { $0 + 1 } ?? 0
            return (targetCount, activationDate, nil)
        case let .intervalDays(interval):
            let activeDays = calendar.dateComponents(
                [.day],
                from: activationDate,
                to: horizon.endDate
            ).day.map { $0 + 1 } ?? 0
            return (Int((Double(activeDays) / Double(interval)).rounded()), activationDate, nil)
        case let .weeklyQuota(count):
            guard let weekStart = calendar.date(byAdding: .day, value: -6, to: horizon.endDate) else {
                return (0, activationDate, nil)
            }
            let fulfillmentStart = max(
                calendar.startOfDay(for: weekStart),
                input.quotaStart(for: task)
            )
            let activeDays = calendar.dateComponents(
                [.day],
                from: fulfillmentStart,
                to: horizon.endDate
            ).day.map { $0 + 1 } ?? 0
            return (
                recurrenceCalculator.proRatedQuota(
                    totalOccurrences: count,
                    activeDays: activeDays,
                    periodDays: 7
                ),
                fulfillmentStart,
                nil
            )
        case .monthlyQuota:
            return nil
        case let .intervalWeeks(interval):
            return rollingIntervalDemand(
                component: .weekOfYear,
                interval: interval,
                task: task,
                activationDate: activationDate,
                horizon: horizon,
                input: input,
                deferredSources: deferredSources
            )
        case let .intervalMonths(interval):
            return rollingIntervalDemand(
                component: .month,
                interval: interval,
                task: task,
                activationDate: activationDate,
                horizon: horizon,
                input: input,
                deferredSources: deferredSources
            )
        }
    }

    private func rollingIntervalDemand(
        component: Calendar.Component,
        interval: Int,
        task: RoomTask,
        activationDate: Date,
        horizon: SchedulingHorizon,
        input: SchedulingInput,
        deferredSources: [ScheduledTask]
    ) -> (targetCount: Int, fulfillmentStartDate: Date, preferredDate: Date?) {
        let calendar = input.calendar
        let completionDates = input.completedTasks.compactMap { completedTask -> Date? in
            guard completedTask.taskId == task.id else {
                return nil
            }
            let completionDate = calendar.startOfDay(for: completedTask.completedAt)
            return completionDate <= horizon.endDate ? completionDate : nil
        }
        let reservationDates = input.scheduledTasks.compactMap { scheduledTask -> Date? in
            guard scheduledTask.taskId == task.id, scheduledTask.status == .planned else {
                return nil
            }
            let reservationDate = calendar.startOfDay(for: scheduledTask.scheduledDate)
            return reservationDate <= horizon.endDate ? reservationDate : nil
        }
        let deferredSourceDates = deferredSources.compactMap { source -> Date? in
            guard source.taskId == task.id else { return nil }
            let sourceDate = calendar.startOfDay(for: source.scheduledDate)
            return sourceDate <= horizon.endDate ? sourceDate : nil
        }
        let latestActivityDate = (completionDates + reservationDates + deferredSourceDates).max()

        let nextPreferredDate: Date?
        if let latestActivityDate {
            guard let date = calendar.date(byAdding: component, value: interval, to: latestActivityDate) else {
                return (0, activationDate, nil)
            }
            nextPreferredDate = date
        } else {
            nextPreferredDate = nil
        }

        let dueDate = max(nextPreferredDate ?? activationDate, activationDate)
        guard dueDate <= horizon.endDate,
              let followingDueDate = calendar.date(byAdding: component, value: interval, to: dueDate) else {
            return (0, activationDate, nextPreferredDate)
        }
        let futureReservationCoversDue = input.scheduledTasks.contains {
            guard $0.taskId == task.id, $0.status == .planned else { return false }
            let date = calendar.startOfDay(for: $0.scheduledDate)
            return date > horizon.endDate && date < followingDueDate
        }
        return (futureReservationCoversDue ? 0 : 1, activationDate, nextPreferredDate)
    }

    private func fulfilledCount(
        for taskID: UUID,
        fulfillmentStartDate: Date,
        horizon: SchedulingHorizon,
        completedTasks: [CompletedTask],
        deferredSources: [ScheduledTask],
        preservedOccurrences: [ScheduledTask],
        urgentCandidates: [SchedulingCandidate],
        calendar: Calendar
    ) -> Int {
        let completionCount = completedTasks.filter {
            let completionDate = calendar.startOfDay(for: $0.completedAt)
            return $0.taskId == taskID
                && completionDate >= fulfillmentStartDate
                && completionDate <= horizon.endDate
        }.count
        let preservedCount = preservedOccurrences.filter {
            $0.taskId == taskID && $0.scheduledDate >= fulfillmentStartDate
        }.count
        let urgentCount = urgentCandidates.filter { $0.task.id == taskID }.count
        let deferredCount = deferredSources.filter {
            let sourceDate = calendar.startOfDay(for: $0.scheduledDate)
            return $0.taskId == taskID && sourceDate >= fulfillmentStartDate && sourceDate <= horizon.endDate
        }.count

        return completionCount + preservedCount + urgentCount + deferredCount
    }
}
