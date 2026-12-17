import Foundation

// MARK: - SchedulingMonthlyRecoveryPlanner

@MainActor
final class SchedulingMonthlyRecoveryPlanner {
    private struct RecoveryContext {
        let currentMonth: Date
        let input: SchedulingInput
        let backlog: [ScheduledTask]
        let recurrenceCalculator: SchedulingRecurrenceCalculator
    }

    // Keep complete chains together, but only examine chains and completions relevant to a month.
    private struct HistoryIndex {
        let input: SchedulingInput
        let backlogIDs: Set<UUID>
        var occurrencesByMonth: [Date: Set<Int>] = [:]
        var occurrencesByID: [UUID: Int] = [:]
        var childrenBySource: [UUID: [Int]] = [:]
        var completionsByMonth: [Date: [Int]] = [:]
        var completionsByOccurrence: [UUID: [Int]] = [:]

        init(input: SchedulingInput, backlog: [ScheduledTask]) {
            self.input = input
            backlogIDs = Set(backlog.map(\.id))
            for (index, occurrence) in input.scheduledTasks.enumerated() {
                occurrencesByID[occurrence.id] = index
                if let month = input.calendar.dateInterval(of: .month, for: occurrence.scheduledDate)?.start {
                    occurrencesByMonth[month, default: []].insert(index)
                }
                if let month = input.calendar.dateInterval(of: .month, for: occurrence.originalScheduledDate)?.start {
                    occurrencesByMonth[month, default: []].insert(index)
                }
                if let sourceID = occurrence.sourceOccurrenceId {
                    childrenBySource[sourceID, default: []].append(index)
                }
            }
            for (index, completion) in input.completedTasks.enumerated() {
                if let month = input.calendar.dateInterval(of: .month, for: completion.completedAt)?.start {
                    completionsByMonth[month, default: []].append(index)
                }
                if let occurrenceID = completion.scheduledTaskId {
                    completionsByOccurrence[occurrenceID, default: []].append(index)
                }
            }
        }

        func monthInput(_ month: Date) -> (SchedulingInput, [ScheduledTask]) {
            var occurrenceIndices = occurrencesByMonth[month] ?? []
            var completionIndices = Set(completionsByMonth[month] ?? [])
            for index in completionIndices {
                if let id = input.completedTasks[index].scheduledTaskId, let occurrence = occurrencesByID[id] {
                    occurrenceIndices.insert(occurrence)
                }
            }
            var queue = Array(occurrenceIndices)
            var position = 0
            while position < queue.count {
                let occurrence = input.scheduledTasks[queue[position]]
                position += 1
                if let source = occurrence.sourceOccurrenceId, let index = occurrencesByID[source],
                   occurrenceIndices.insert(index).inserted { queue.append(index) }
                for index in childrenBySource[occurrence.id] ?? [] where occurrenceIndices.insert(index).inserted {
                    queue.append(index)
                }
                completionIndices.formUnion(completionsByOccurrence[occurrence.id] ?? [])
            }
            let occurrences = occurrenceIndices.sorted().map { input.scheduledTasks[$0] }
            let completions = completionIndices.sorted().map { input.completedTasks[$0] }
            return (SchedulingInput(tasks: input.tasks, scheduledTasks: occurrences, completedTasks: completions,
                                    skippedTasks: [], today: input.today, dailyLimit: input.dailyLimit,
                                    calendar: input.calendar), occurrences.filter { backlogIDs.contains($0.id) })
        }
    }

    private let monthlyPlanner = SchedulingMonthlyQuotaPlanner()

    func makeBacklogs(input: SchedulingInput, analysis: SchedulingOccurrenceAnalysis,
                      recurrenceCalculator: SchedulingRecurrenceCalculator) -> [ScheduledTask] {
        guard let currentMonth = input.calendar.dateInterval(of: .month, for: input.today)?.start else { return [] }
        let scheduledByTask = Dictionary(grouping: input.scheduledTasks, by: \.taskId)
        let completedByTask = Dictionary(grouping: input.completedTasks, by: \.taskId)
        let backlogByTask = Dictionary(grouping: analysis.backlogOccurrences, by: \.taskId)
        return input.tasks.flatMap { task -> [ScheduledTask] in
            guard !analysis.invalidTaskIDs.contains(task.id),
                  case let .monthlyQuota(quota) = recurrenceCalculator.rule(for: task.frequency),
                  let firstMonth = input.calendar.dateInterval(of: .month, for: task.createdAt)?.start,
                  firstMonth < currentMonth else { return [] }
            let taskInput = SchedulingInput(
                tasks: [task], scheduledTasks: scheduledByTask[task.id] ?? [],
                completedTasks: completedByTask[task.id] ?? [], skippedTasks: [],
                today: input.today, dailyLimit: input.dailyLimit, calendar: input.calendar
            )
            return backlogs(for: task, quota: quota, from: firstMonth, context: RecoveryContext(
                currentMonth: currentMonth, input: taskInput, backlog: backlogByTask[task.id] ?? [],
                recurrenceCalculator: recurrenceCalculator
            ))
        }
    }

    private func backlogs(for task: RoomTask, quota: Int, from firstMonth: Date,
                          context: RecoveryContext) -> [ScheduledTask] {
        let calendar = context.input.calendar
        let history = HistoryIndex(input: context.input, backlog: context.backlog)
        var monthStart = firstMonth
        var result: [ScheduledTask] = []
        while monthStart < context.currentMonth,
              let interval = calendar.dateInterval(of: .month, for: monthStart), interval.end > monthStart,
              let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) {
            let periodStart = max(monthStart, calendar.startOfDay(for: task.createdAt))
            let activeDays = (calendar.dateComponents([.day], from: periodStart, to: lastDay).day ?? -1) + 1
            let monthDays = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 0
            let target = context.recurrenceCalculator.proRatedQuota(
                totalOccurrences: quota, activeDays: activeDays, periodDays: monthDays
            )
            let horizon = SchedulingHorizon(startDate: lastDay, endDate: lastDay, days: [lastDay])
            let (monthInput, monthBacklog) = history.monthInput(monthStart)
            let monthContext = SchedulingMonthlyQuotaPlanner.Context(
                input: monthInput, horizon: horizon,
                preservedOccurrences: monthInput.scheduledTasks.filter { $0.status == .planned },
                backlogOccurrences: monthBacklog, deferredSources: monthInput.deferredSources(after: lastDay),
                urgentCandidates: [], urgentAllocations: [], recurrenceCalculator: context.recurrenceCalculator
            )
            let fulfilled = monthlyPlanner.fulfillmentCount(
                for: task.id, from: periodStart, through: lastDay, context: monthContext, includeHistoricalChains: true
            )
            result += (0 ..< max(0, target - fulfilled)).map { _ in
                ScheduledTask(taskId: task.id, scheduledDate: interval.end, originalScheduledDate: lastDay,
                              status: .postponed, createdAt: context.input.today, updatedAt: context.input.today)
            }
            monthStart = interval.end
        }
        return result
    }
}
