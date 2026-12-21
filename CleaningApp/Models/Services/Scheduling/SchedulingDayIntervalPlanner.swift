import Foundation

// MARK: - SchedulingDayIntervalPlanner

@MainActor
final class SchedulingDayIntervalPlanner {
    private struct PlanningContext {
        let firstDue: Date
        let activationDate: Date
        let previousActivity: Date?
        let fixedDates: [Date]
        let referenceDates: [Date]
        let horizon: SchedulingHorizon
        let calendar: Calendar
    }

    func makeCandidates(
        for task: RoomTask,
        interval: Int,
        input: SchedulingInput,
        horizon: SchedulingHorizon,
        urgentCandidates: [SchedulingCandidate],
        deferredSources: [ScheduledTask]
    ) -> [SchedulingCandidate] {
        let calendar = input.calendar
        let activationDate = max(horizon.startDate, calendar.startOfDay(for: task.createdAt))
        guard activationDate <= horizon.endDate else { return [] }

        let activityDates = activityDates(for: task.id, input: input, deferredSources: deferredSources,
                                          through: horizon.endDate)
        let previousActivity = activityDates.filter { $0 < activationDate }.max()
        let reservations = reservationDates(for: task.id, input: input, startingAt: activationDate)
        let currentActivityDates = activityDates.filter { $0 >= activationDate }
        let urgentDates = urgentCandidates.filter { $0.task.id == task.id }.map {
            max(activationDate, calendar.startOfDay(for: $0.earliestDate))
        }
        let fixedDates = Array(Set(reservations + currentActivityDates + urgentDates)).sorted()
        let referenceDates = (previousActivity.map { [$0] } ?? []) + reservations + currentActivityDates
        guard let firstDue = firstDueDate(after: previousActivity, startingAt: activationDate,
                                          interval: interval, calendar: calendar) else { return [] }
        return candidates(
            task: task, interval: interval, context: PlanningContext(
                firstDue: firstDue, activationDate: activationDate, previousActivity: previousActivity,
                fixedDates: fixedDates, referenceDates: referenceDates, horizon: horizon, calendar: calendar
            )
        )
    }

    // MARK: - Private

    private func activityDates(for taskID: UUID, input: SchedulingInput, deferredSources: [ScheduledTask],
                               through endDate: Date) -> [Date] {
        let completionDates = input.completedTasks.compactMap { completion -> Date? in
            guard completion.taskId == taskID else { return nil }
            let date = input.calendar.startOfDay(for: completion.completedAt)
            return date <= endDate ? date : nil
        }
        let deferredSourceDates = deferredSources.compactMap { source -> Date? in
            guard source.taskId == taskID else { return nil }
            let date = input.calendar.startOfDay(for: source.scheduledDate)
            return date <= endDate ? date : nil
        }
        return completionDates + deferredSourceDates
    }

    private func reservationDates(for taskID: UUID, input: SchedulingInput, startingAt activationDate: Date) -> [Date] {
        input.scheduledTasks.compactMap { occurrence -> Date? in
            guard occurrence.taskId == taskID, occurrence.status == .planned else { return nil }
            let date = input.calendar.startOfDay(for: occurrence.scheduledDate)
            return date >= activationDate ? date : nil
        }
    }

    private func firstDueDate(after previousActivity: Date?, startingAt activationDate: Date,
                              interval: Int, calendar: Calendar) -> Date? {
        guard let previousActivity else { return activationDate }
        guard let due = calendar.date(byAdding: .day, value: interval, to: previousActivity) else { return nil }
        return max(activationDate, due)
    }

    private func candidates(
        task: RoomTask,
        interval: Int,
        context: PlanningContext
    ) -> [SchedulingCandidate] {
        var due = context.firstDue
        var fixedIndex = 0
        var lastAnchor = context.previousActivity
        var result: [SchedulingCandidate] = []
        while due <= context.horizon.endDate {
            if fixedIndex < context.fixedDates.count {
                let fixed = context.fixedDates[fixedIndex]
                let distance = context.calendar.dateComponents([.day], from: due, to: fixed).day ?? 0
                if fixed <= due || distance < interval {
                    guard let next = context.calendar.date(byAdding: .day, value: interval, to: fixed) else { break }
                    due = max(due, next)
                    lastAnchor = fixed
                    fixedIndex += 1
                    continue
                }
            }
            result.append(SchedulingCandidate(
                task: task,
                kind: .regular,
                earliestDate: context.activationDate,
                preferredDate: due,
                preferredIntervalDays: interval,
                intervalAnchorDate: lastAnchor,
                spacingReferenceDates: context.referenceDates
            ))
            lastAnchor = due
            guard let next = context.calendar.date(byAdding: .day, value: interval, to: due) else { break }
            due = next
        }
        return result
    }
}
