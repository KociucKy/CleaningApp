import Foundation
import UserDefaultsKit

// MARK: - CoreInteractor

@MainActor
struct CoreInteractor {
	// MARK: - Properties

	private let roomManager: RoomManager
	private let roomTaskManager: RoomTaskManager
	private let scheduledTaskManager: ScheduledTaskManager
	private let completedTaskManager: CompletedTaskManager
	private let skippedTaskManager: SkippedTaskManager
	private let cleaningScheduleCoordinator: CleaningScheduleCoordinator
	private let taskScheduleUpdateService: TaskScheduleUpdateService
	private let completionHistoryService: CompletionHistoryService
	private let completionReconciliationService: CompletionReconciliationService
	private let notificationScheduler: any NotificationScheduling
	private let completionTrendService: any CompletionTrendServicing
	private let onboardingState: OnboardingState

	var onboardingCompletionToken: Int {
		onboardingState.completionToken
	}

	// MARK: - Init

	init(container: DependencyContainer) {
		roomManager = container.resolve(RoomManager.self)!
		roomTaskManager = container.resolve(RoomTaskManager.self)!
		scheduledTaskManager = container.resolve(ScheduledTaskManager.self)!
		completedTaskManager = container.resolve(CompletedTaskManager.self)!
		skippedTaskManager = container.resolve(SkippedTaskManager.self)!
		cleaningScheduleCoordinator = container.resolve(CleaningScheduleCoordinator.self)!
		taskScheduleUpdateService = container.resolve(TaskScheduleUpdateService.self)!
		completionHistoryService = container.resolve(CompletionHistoryService.self)!
		completionReconciliationService = container.resolve(CompletionReconciliationService.self)!
		notificationScheduler = container.resolve(NotificationScheduling.self)!
		completionTrendService = container.resolve(CompletionTrendServicing.self)!
		onboardingState = container.resolve(OnboardingState.self)!
	}

	// MARK: - Room Manager

	func fetchAllRooms() throws -> [Room] {
		try roomManager.fetchAll()
	}

	func saveRoom(_ item: Room) throws {
		try roomManager.save(item)
		try refreshScheduleAfterStructureChange()
	}

	func updateRoom(_ item: Room) throws {
		try roomManager.update(item)
		try refreshScheduleAfterStructureChange()
	}

	func deleteRoom(_ item: Room) throws {
		let roomTasks = try roomTaskManager.fetchAll(for: item.id)
		for task in roomTasks {
			try deleteScheduledOccurrences(for: task.id)
			try roomTaskManager.delete(task)
		}
		try roomManager.delete(item)
		try refreshScheduleAfterStructureChange()
	}

	func saveCustomRoom(name: String, icon: String) throws {
		let room = Room(
			name: name,
			kind: .customRoom,
			isCustom: true,
			customIcon: icon
		)
		try roomManager.save(room)
		try refreshScheduleAfterStructureChange()
	}

	// MARK: - Room Task Manager

	func fetchAllRoomTasks() throws -> [RoomTask] {
		try roomTaskManager.fetchAll()
	}

	func fetchAllRoomTasks(for roomId: UUID) throws -> [RoomTask] {
		try roomTaskManager.fetchAll(for: roomId)
	}

	func saveRoomTask(_ item: RoomTask) throws {
		try roomTaskManager.save(item)
		try refreshScheduleAfterStructureChange()
	}

	func deleteRoomTask(_ item: RoomTask) throws {
		try deleteScheduledOccurrences(for: item.id)
		try roomTaskManager.delete(item)
		try refreshScheduleAfterStructureChange()
	}

	func updateRoomTask(_ item: RoomTask) throws {
		try taskScheduleUpdateService.update(item, today: Date(), dailyLimit: dailyScheduleLimit())
	}

	// MARK: - Schedule

	func fetchAllScheduledTasks() throws -> [ScheduledTask] {
		try scheduledTaskManager.fetchAll()
	}

	func fetchScheduleCompletions(from start: Date, until end: Date, occurrenceIDs: [UUID]) throws -> [CompletedTask] {
		try completedTaskManager.fetchForSchedule(from: start, until: end, occurrenceIDs: occurrenceIDs)
	}

	func deleteHistoryOnlyCompletion(id: UUID) throws {
		try completionReconciliationService.deleteHistoryOnly(id: id)
	}

	func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
		cleaningScheduleCoordinator.backlogOccurrences(in: scheduledTasks)
	}

	func activeBacklogOccurrences(in scheduledTasks: [ScheduledTask], asOf date: Date) -> [ScheduledTask] {
		cleaningScheduleCoordinator.activeBacklogOccurrences(in: scheduledTasks, asOf: date)
	}

	func refreshSchedule(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
		try cleaningScheduleCoordinator.refresh(today: today, dailyLimit: dailyLimit)
	}

	func ensureScheduleCurrent(today: Date) throws {
		try cleaningScheduleCoordinator.ensureCurrent(today: today, dailyLimit: dailyScheduleLimit())
	}

	func dailyScheduleLimit() -> Int {
		UserDefaultsStore.standard.get(.dailyScheduleLimit)
	}

	func updateDailyScheduleLimit(_ dailyLimit: Int) throws {
		let updatedLimit = min(max(dailyLimit, 5), 120)
		guard updatedLimit != dailyScheduleLimit() else { return }
		try cleaningScheduleCoordinator.replan(today: Date(), dailyLimit: updatedLimit)
		UserDefaultsStore.standard.set(updatedLimit, for: .dailyScheduleLimit)
	}

	func completeScheduledTask(
		id: UUID,
		completedAt: Date,
		measuredDuration: Int? = nil
	) throws {
		try cleaningScheduleCoordinator.complete(
			scheduledTaskId: id,
			completedAt: completedAt,
			measuredDuration: measuredDuration
		)
	}

	func uncompleteScheduledTask(
		id: UUID,
		uncompletedAt: Date,
		dailyLimit: Int
	) throws -> ScheduleMutation {
		try cleaningScheduleCoordinator.uncomplete(
			scheduledTaskId: id,
			uncompletedAt: uncompletedAt,
			dailyLimit: dailyLimit
		)
	}

	func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
		try cleaningScheduleCoordinator.skip(
			scheduledTaskId: id,
			skippedAt: skippedAt,
			dailyLimit: dailyLimit
		)
	}

	func rescheduleScheduledTask(
		id: UUID,
		for scheduledDate: Date,
		rescheduledAt: Date
	) throws {
		try cleaningScheduleCoordinator.reschedule(
			scheduledTaskId: id,
			for: scheduledDate,
			rescheduledAt: rescheduledAt,
			dailyLimit: dailyScheduleLimit()
		)
	}

	func undoRescheduleScheduledTask(id: UUID, restoredAt: Date) throws {
		try cleaningScheduleCoordinator.undoReschedule(
			scheduledTaskId: id,
			restoredAt: restoredAt
		)
	}

	func undoSkipScheduledTask(id: UUID, restoredAt: Date) throws {
		try cleaningScheduleCoordinator.undoSkip(scheduledTaskId: id, restoredAt: restoredAt)
	}

	func endScheduleDay(endedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
		try cleaningScheduleCoordinator.endDay(endedAt: endedAt, dailyLimit: dailyLimit)
	}

	// MARK: - Private

	private func refreshScheduleAfterStructureChange() throws {
		try cleaningScheduleCoordinator.refresh(
			today: Date(),
			dailyLimit: dailyScheduleLimit()
		)
	}

	private func deleteScheduledOccurrences(for roomTaskID: UUID) throws {
		let scheduledOccurrences = try scheduledTaskManager.fetchAll(for: roomTaskID)
		for occurrence in scheduledOccurrences {
			try scheduledTaskManager.delete(occurrence)
		}
	}

	// MARK: - Completed Task Manager

	func fetchAllCompletedTasks() throws -> [CompletedTask] {
		try completedTaskManager.fetchAll()
	}

	func fetchAllCompletedTasks(for taskId: UUID) throws -> [CompletedTask] {
		try completedTaskManager.fetchAll(for: taskId)
	}

	func fetchAllCompletedTasks(forTaskIDs taskIDs: [UUID]) throws -> [CompletedTask] {
		try completedTaskManager.fetchAll(forTaskIDs: taskIDs)
	}

	func fetchAllCompletedTasks(forRoomId roomId: UUID) throws -> [CompletedTask] {
		try completedTaskManager.fetchAll(forRoomId: roomId)
	}

	func fetchCompletedTasks(
		forRoomId roomId: UUID,
		limit: Int,
		offset: Int
	) throws -> [CompletedTask] {
		try completionHistoryService.fetch(forRoomID: roomId, limit: limit, offset: offset)
	}

	func saveCompletedTask(_ item: CompletedTask) throws {
		try completionReconciliationService.record(item, recordedAt: Date())
	}

	func updateCompletedTask(_ item: CompletedTask) throws {
		try completionReconciliationService.edit(item, editedAt: Date())
	}

	func deleteCompletedTask(_ item: CompletedTask) throws {
		try cleaningScheduleCoordinator.deleteCompletion(item, deletedAt: Date(), dailyLimit: dailyScheduleLimit())
	}

	// MARK: - Completion Trend Service

	func makeCompletionTrend(
		from completedTasks: [CompletedTask],
		tasks: [RoomTask],
		range: CompletionTrendRange
	) -> [CompletionChartDataPoint] {
		completionTrendService.makeCompletionTrend(
			from: completedTasks,
			tasks: tasks,
			range: range
		)
	}

	// MARK: - Skipped Task Manager

	func fetchAllSkippedTasks() throws -> [SkippedTask] {
		try skippedTaskManager.fetchAll()
	}

	func fetchAllSkippedTasks(for taskId: UUID) throws -> [SkippedTask] {
		try skippedTaskManager.fetchAll(for: taskId)
	}

	func saveSkippedTask(_ item: SkippedTask) throws {
		try skippedTaskManager.save(item)
	}

	func deleteSkippedTask(_ item: SkippedTask) throws {
		try skippedTaskManager.delete(item)
	}
}
