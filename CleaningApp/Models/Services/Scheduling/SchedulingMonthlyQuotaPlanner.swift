import Foundation

// MARK: - SchedulingMonthlyQuotaPlanner

@MainActor
final class SchedulingMonthlyQuotaPlanner {
    struct Context {
        let input: SchedulingInput
        let horizon: SchedulingHorizon
        let preservedOccurrences: [ScheduledTask]
        let backlogOccurrences: [ScheduledTask]
        let deferredSources: [ScheduledTask]
        let urgentCandidates: [SchedulingCandidate]
        let urgentAllocations: [ScheduledCandidateAllocation]
        let recurrenceCalculator: SchedulingRecurrenceCalculator
    }

    func makeCandidates(for task: RoomTask, quota: Int, context: Context) -> [SchedulingCandidate] {
        let calendar = context.input.calendar
        let starts = Set(context.horizon.days.compactMap {
            calendar.dateInterval(of: .month, for: $0)?.start
        })
        return starts.sorted().flatMap { monthStart in
            candidates(for: task, quota: quota, monthStart: monthStart, context: context)
        }
    }

    // MARK: - Private

    private func candidates(
        for task: RoomTask, quota: Int, monthStart: Date, context: Context
    ) -> [SchedulingCandidate] {
        let calendar = context.input.calendar
        guard let interval = calendar.dateInterval(of: .month, for: monthStart),
              let monthEnd = calendar.date(byAdding: .day, value: -1, to: interval.end) else { return [] }
        let periodStart = max(monthStart, calendar.startOfDay(for: task.createdAt))
        let periodEnd = min(monthEnd, context.horizon.endDate)
        let earliestDate = max(periodStart, context.horizon.startDate)
        guard earliestDate <= periodEnd else { return [] }
        let activeDays = dayCount(from: periodStart, through: monthEnd, calendar: calendar)
        let throughDays = dayCount(from: periodStart, through: periodEnd, calendar: calendar)
        let monthDays = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 0
        let periodQuota = context.recurrenceCalculator.proRatedQuota(
            totalOccurrences: quota, activeDays: activeDays, periodDays: monthDays
        )
        let target = context.recurrenceCalculator.proRatedQuota(
            totalOccurrences: periodQuota, activeDays: throughDays, periodDays: activeDays
        )
        let fulfilled = fulfillmentCount(for: task.id, from: periodStart, through: periodEnd, context: context)
        let backlogDate = periodEnd == monthEnd ? interval.end : nil
        return (0 ..< max(0, target - fulfilled)).map { _ in
            SchedulingCandidate(task: task, kind: .regular, earliestDate: earliestDate,
                                latestDate: periodEnd, backlogDate: backlogDate)
        }
    }

    func fulfillmentCount(for taskID: UUID, from start: Date, through end: Date, context: Context,
                          includeHistoricalChains: Bool = false) -> Int {
        let calendar = context.input.calendar
        func isInPeriod(_ date: Date) -> Bool {
            let day = calendar.startOfDay(for: date)
            return day >= start && day <= end
        }
        let periodCompletions = context.input.completedTasks.filter {
            $0.taskId == taskID && isInPeriod($0.completedAt)
        }
        let periodReservations = context.preservedOccurrences.filter {
            $0.taskId == taskID && isInPeriod($0.scheduledDate)
                && (!includeHistoricalChains || calendar.startOfDay(for: $0.originalScheduledDate) >= start)
        }
        let periodDeferred = context.deferredSources.filter {
            $0.taskId == taskID && isInPeriod($0.scheduledDate)
                && (!includeHistoricalChains || calendar.startOfDay(for: $0.originalScheduledDate) >= start)
        }
        let movedSources = movedSources(for: taskID, from: start, context: context,
                                        includeHistoricalChains: includeHistoricalChains, isInPeriod: isInPeriod)
        let periodUrgent = urgentCandidates(for: taskID, context: context, isInPeriod: isInPeriod)
        let representedIDs = Set(
            periodCompletions.compactMap(\.scheduledTaskId) + periodReservations.map(\.id)
                + periodDeferred.map(\.id) + movedSources.map(\.id)
                + periodUrgent.compactMap(\.sourceOccurrenceId)
        )
        let representedAncestors = ancestorIDs(of: representedIDs, occurrences: context.input.scheduledTasks)
        let urgentSourceIDs = Set(context.urgentCandidates.compactMap(\.sourceOccurrenceId))
        let pending = context.backlogOccurrences.filter {
            $0.taskId == taskID && !urgentSourceIDs.contains($0.id) && isInPeriod($0.originalScheduledDate)
        }
        let pendingIDs = Set(pending.map(\.id))
        let excluded = urgentSourceIDs.union(pendingIDs).union(representedAncestors)
        let carried = carriedCount(for: taskID, excluding: excluded, context: context, isInPeriod: isInPeriod)
        let historical = includeHistoricalChains ? historicalChainCount(
            taskID: taskID, start: start, represented: representedIDs.union(pendingIDs).union(urgentSourceIDs),
            context: context, isInPeriod: isInPeriod
        ) : 0
        return periodCompletions.count + periodReservations.count + periodDeferred.count + movedSources.count
            + periodUrgent.count + pending.count + carried + historical
    }

    private func movedSources(
        for taskID: UUID, from start: Date, context: Context,
        includeHistoricalChains: Bool, isInPeriod: (Date) -> Bool
    ) -> [ScheduledTask] {
        let calendar = context.input.calendar
        let byID = Dictionary(context.input.scheduledTasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let deferredIDs = Set(context.deferredSources.map(\.id))
        return context.input.scheduledTasks.compactMap { occurrence -> ScheduledTask? in
            guard occurrence.taskId == taskID, occurrence.status == .planned,
                  !isInPeriod(occurrence.scheduledDate), let sourceID = occurrence.sourceOccurrenceId,
                  !deferredIDs.contains(sourceID), let source = byID[sourceID],
                  isInPeriod(source.scheduledDate),
                  !includeHistoricalChains || calendar.startOfDay(for: source.originalScheduledDate) >= start
            else { return nil }
            return source
        }
    }

    private func urgentCandidates(
        for taskID: UUID, context: Context, isInPeriod: (Date) -> Bool
    ) -> [SchedulingCandidate] {
        context.urgentCandidates.filter { candidate in
            guard candidate.task.id == taskID else { return false }
            let originMatches = candidate.originalScheduledDate.map(isInPeriod) ?? false
            let allocationMatches = context.urgentAllocations.contains {
                $0.candidate.id == candidate.id && isInPeriod($0.scheduledDate)
            }
            return originMatches || allocationMatches
        }
    }

    private func historicalChainCount(
        taskID: UUID, start: Date, represented: Set<UUID>, context: Context, isInPeriod: (Date) -> Bool
    ) -> Int {
        let occurrences = context.input.scheduledTasks
        let representedAncestors = ancestorIDs(of: represented, occurrences: occurrences)
        let activeChildren = Dictionary(grouping: occurrences.filter {
            $0.status != .cancelled && $0.sourceOccurrenceId != nil
        }, by: \.sourceOccurrenceId)
        let completions = Dictionary(grouping: context.input.completedTasks.compactMap { completion in
            completion.scheduledTaskId.map { ($0, completion) }
        }, by: { $0.0 })
        let calendar = context.input.calendar
        return occurrences.filter { root in
            guard isEligibleHistoricalRoot(root, for: taskID, excluding: representedAncestors,
                                           calendar: calendar, isInPeriod: isInPeriod),
                  activeChildren[root.id] != nil,
                  let terminal = terminalOccurrence(from: root, activeChildren: activeChildren) else { return false }
            if terminal.status == .completed {
                let completionDate = completions[terminal.id]?.map { $0.1.completedAt }.min() ?? terminal.scheduledDate
                return calendar.startOfDay(for: completionDate) >= start
            }
            return terminal.status == .planned || terminal.status == .postponed
        }.count
    }

    private func isEligibleHistoricalRoot(
        _ root: ScheduledTask, for taskID: UUID, excluding representedAncestors: Set<UUID>,
        calendar: Calendar, isInPeriod: (Date) -> Bool
    ) -> Bool {
        root.taskId == taskID && root.sourceOccurrenceId == nil
            && isInPeriod(root.originalScheduledDate) && !representedAncestors.contains(root.id)
            && calendar.startOfDay(for: root.scheduledDate) <= calendar.startOfDay(for: root.originalScheduledDate)
            && (root.status == .postponed || root.status == .skipped)
    }

    private func terminalOccurrence(
        from root: ScheduledTask, activeChildren: [UUID?: [ScheduledTask]]
    ) -> ScheduledTask? {
        var current = root
        var visited = Set<UUID>()
        while let children = activeChildren[current.id], children.count == 1, let child = children.first {
            guard visited.insert(current.id).inserted else { return nil }
            current = child
        }
        guard activeChildren[current.id] == nil else { return nil }
        return current
    }

    private func carriedCount(
        for taskID: UUID, excluding ids: Set<UUID>, context: Context, isInPeriod: (Date) -> Bool
    ) -> Int {
        let calendar = context.input.calendar
        return context.input.scheduledTasks.filter {
            $0.taskId == taskID && $0.status == .postponed && $0.sourceOccurrenceId == nil
                && !ids.contains($0.id)
                && calendar.startOfDay(for: $0.scheduledDate) > calendar.startOfDay(for: $0.originalScheduledDate)
                && isInPeriod($0.originalScheduledDate)
        }.count
    }

    private func ancestorIDs(of ids: Set<UUID>, occurrences: [ScheduledTask]) -> Set<UUID> {
        let byID = Dictionary(occurrences.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ancestors = Set<UUID>()
        for id in ids {
            var current: UUID? = id
            while let next = current, ancestors.insert(next).inserted {
                current = byID[next]?.sourceOccurrenceId
            }
        }
        return ancestors
    }

    private func dayCount(from start: Date, through end: Date, calendar: Calendar) -> Int {
        guard start <= end else { return 0 }
        return calendar.dateComponents([.day], from: start, to: end).day.map { $0 + 1 } ?? 0
    }
}
