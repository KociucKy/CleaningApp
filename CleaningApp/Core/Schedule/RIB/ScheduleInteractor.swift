import Foundation

@MainActor
protocol ScheduleInteractor {
	func ensureScheduleCurrent(today: Date) throws
	func fetchAllRooms() throws -> [Room]
	func fetchAllRoomTasks() throws -> [RoomTask]
	func fetchAllScheduledTasks() throws -> [ScheduledTask]
	func fetchScheduleCompletions(from start: Date, until end: Date, occurrenceIDs: [UUID]) throws -> [CompletedTask]
	func deleteHistoryOnlyCompletion(id: UUID) throws
	func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask]
	func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws
	func uncompleteScheduledTask(id: UUID, uncompletedAt: Date, dailyLimit: Int) throws -> ScheduleMutation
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
	func dailyScheduleLimit() -> Int
}

extension CoreInteractor: ScheduleInteractor {}
