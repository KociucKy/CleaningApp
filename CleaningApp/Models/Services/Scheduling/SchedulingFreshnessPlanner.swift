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
}
