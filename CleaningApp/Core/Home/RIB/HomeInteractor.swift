import Foundation

// MARK: - HomeInteractor

@MainActor
protocol HomeInteractor {
    var onboardingCompletionToken: Int { get }
    var scheduleRevision: Int { get }
    func ensureScheduleCurrent(today: Date) throws
    func fetchScheduleSnapshot(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot
    func fetchHomeActivityStats(schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar) throws -> GamificationStats
    func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws
    func undoCompletion(id: UUID, historyOnlyCompletionID: UUID?, undoneAt: Date, dailyLimit: Int) throws
    func moveScheduledTaskToTomorrow(id: UUID, at date: Date) throws
    func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation
    func dailyScheduleLimit() throws -> Int
}

extension CoreInteractor: HomeInteractor {}
