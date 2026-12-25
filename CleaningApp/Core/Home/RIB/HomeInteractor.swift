import Foundation

// MARK: - HomeInteractor

@MainActor
protocol HomeInteractor {
	var onboardingCompletionToken: Int { get }
	var scheduleRevision: Int { get }
	func ensureScheduleCurrent(today: Date) throws
	func fetchScheduleSnapshot(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot
	func fetchAllCompletedTasks() throws -> [CompletedTask]
	func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws
	func undoCompletion(id: UUID, historyOnlyCompletionID: UUID?, undoneAt: Date, dailyLimit: Int) throws
	func rescheduleScheduledTask(id: UUID, for scheduledDate: Date, rescheduledAt: Date) throws
	func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation
	func dailyScheduleLimit() throws -> Int
}

extension CoreInteractor: HomeInteractor {}
