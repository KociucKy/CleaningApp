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
            let monthContext = SchedulingMonthlyQuotaPlanner.Context(
                input: context.input, horizon: horizon,
                preservedOccurrences: context.input.scheduledTasks.filter { $0.status == .planned },
                backlogOccurrences: context.backlog, deferredSources: context.input.deferredSources(after: lastDay),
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
