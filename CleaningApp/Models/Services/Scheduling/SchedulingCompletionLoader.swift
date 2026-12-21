import Foundation

// MARK: - SchedulingCompletionLoader

@MainActor
final class SchedulingCompletionLoader {
    // MARK: - Properties

    private let completed: CompletedTaskManager
    private let scheduler: SchedulingService
    private let recurrenceCalculator: any SchedulingRecurrenceRuleProviding

    // MARK: - Init

    init(completed: CompletedTaskManager, scheduler: SchedulingService,
         recurrenceCalculator: any SchedulingRecurrenceRuleProviding) {
        self.completed = completed
        self.scheduler = scheduler
        self.recurrenceCalculator = recurrenceCalculator
    }

    // MARK: - Methods

    func load(tasks: [RoomTask], occurrences: [ScheduledTask], today: Date, calendar: Calendar,
              excludingCompletionIDs: Set<UUID> = []) throws
        -> [CompletedTask] {
        let horizon = scheduler.makeHorizon(today: today, calendar: calendar)
        guard let weekStart = calendar.date(byAdding: .day, value: -6, to: horizon.endDate),
              let end = calendar.date(byAdding: .day, value: 1, to: horizon.endDate) else {
            return try completed.fetchAll().filter { !excludingCompletionIDs.contains($0.id) }
        }
        var monthlyIDs: [UUID] = []
        var intervalIDs: [UUID] = []
        for task in tasks {
            switch recurrenceCalculator.rule(for: task.frequency) {
            case .monthlyQuota:
                monthlyIDs.append(task.id)
            case let .intervalDays(days) where days > 1:
                intervalIDs.append(task.id)
            case .intervalWeeks, .intervalMonths:
                intervalIDs.append(task.id)
            default:
                break
            }
        }
        let plannedIDs = occurrences.filter {
            $0.status == .planned && $0.scheduledDate >= horizon.startDate && $0.scheduledDate < end
        }.map(\.id)
        return try completed.fetchForPlanning(monthlyTaskIDs: monthlyIDs, intervalTaskIDs: intervalIDs,
                                              from: weekStart, until: end, plannedOccurrenceIDs: plannedIDs,
                                              excludingIDs: excludingCompletionIDs)
    }
}
