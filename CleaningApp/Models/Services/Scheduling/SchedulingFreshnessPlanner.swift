import Foundation

// MARK: - SchedulingFreshnessPlanner

@MainActor
final class SchedulingFreshnessPlanner {
    enum Action: Equatable {
        case none
        case refresh
        case endDay(Date)
    }

    private let scheduler: SchedulingService

    init(scheduler: SchedulingService = SchedulingService()) {
        self.scheduler = scheduler
    }

    func action(today: Date, occurrences: [ScheduledTask], calendar: Calendar) throws -> Action {
        let start = calendar.startOfDay(for: today)
        let planned = occurrences.filter { $0.status == .planned }
        if planned.contains(where: { calendar.startOfDay(for: $0.scheduledDate) < start }) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: start) else {
                throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
            }
            return .endDay(yesterday)
        }
        let horizon = scheduler.makeHorizon(today: start, calendar: calendar)
        let hasPlan = planned.contains {
            let day = calendar.startOfDay(for: $0.scheduledDate)
            return day >= horizon.startDate && day <= horizon.endDate
        }
        return hasPlan ? .none : .refresh
    }

    static func protectedDay(in input: SchedulingInput) -> Date? {
        let today = input.calendar.startOfDay(for: input.today)
        let todaysOccurrences = input.scheduledTasks.filter {
            input.calendar.isDate($0.scheduledDate, inSameDayAs: today)
        }
        let hasCompletionToday = input.completedTasks.contains {
            input.calendar.isDate($0.completedAt, inSameDayAs: today)
        }
        if hasCompletionToday || todaysOccurrences.contains(where: { $0.status != .postponed }) {
            return today
        }

        // A postponed occurrence on its own can be backlog that was never assigned.
        let todaysIDs = Set(todaysOccurrences.map(\.id))
        guard !todaysIDs.isEmpty else { return nil }
        let hasMovedAssignment = input.scheduledTasks.contains { successor in
            guard let sourceID = successor.sourceOccurrenceId else { return false }
            return successor.scheduledDate >= today && successor.status != .cancelled && todaysIDs.contains(sourceID)
        }
        return hasMovedAssignment ? today : nil
    }
}
