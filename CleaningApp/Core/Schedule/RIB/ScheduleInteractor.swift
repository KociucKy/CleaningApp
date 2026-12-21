import Foundation

@MainActor
protocol ScheduleInteractor {
	var scheduleRevision: Int { get }
	func ensureScheduleCurrent(today: Date) throws
	func fetchScheduleSnapshot(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot
	func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws
	func undoCompletion(id: UUID, historyOnlyCompletionID: UUID?, undoneAt: Date, dailyLimit: Int) throws
	func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation
	func rescheduleScheduledTask(
		id: UUID,
		for scheduledDate: Date,
		rescheduledAt: Date
	) throws
	func undoRescheduleScheduledTask(id: UUID, restoredAt: Date) throws
	func undoSkipScheduledTask(id: UUID, restoredAt: Date) throws
	func endScheduleDay(endedAt: Date, dailyLimit: Int) throws -> ScheduleMutation
	func refreshSchedule(today: Date, dailyLimit: Int) throws -> ScheduleMutation
	func dailyScheduleLimit() throws -> Int
}

extension CoreInteractor: ScheduleInteractor {}
