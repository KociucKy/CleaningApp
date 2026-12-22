import Foundation

// MARK: - ScheduleFreshStartInteractor

@MainActor
protocol ScheduleFreshStartInteractor {
    func shouldOfferFreshStart(today: Date) throws -> Bool
    func recordScheduleActivity(at date: Date)
    func finishScheduleFreshStart(at date: Date)

    #if DEV || MOCK
    var hasPendingScheduleSimulation: Bool { get }
    #endif
}

extension CoreInteractor: ScheduleFreshStartInteractor {}
