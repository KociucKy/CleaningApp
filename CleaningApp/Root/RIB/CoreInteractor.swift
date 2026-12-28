import Foundation

// MARK: - CoreInteractor

@MainActor
struct CoreInteractor {
	// MARK: - Properties

	private let roomManager: RoomManager
	private let roomTaskManager: RoomTaskManager
	private let completedTaskManager: CompletedTaskManager
	private let activityHistory: GamificationHistoryStore
	private let skippedTaskManager: SkippedTaskManager
	private let cleaningScheduleCoordinator: CleaningScheduleCoordinator
	private let dailyScheduleLimitService: DailyScheduleLimitService
	private let scheduleReadService: ScheduleReadService
	private let scheduleChanges: ScheduleChangeTracker
	private let scheduleActivity = ScheduleActivityStore()
	private let taskScheduleUpdateCoordinator: TaskScheduleUpdateCoordinator
	private let roomStructureScheduleCoordinator: RoomStructureScheduleCoordinator
	private let completionHistoryReadService: CompletionHistoryReadService
	private let completionReconciliationCoordinator: CompletionReconciliationCoordinator
	private let notificationScheduler: any NotificationScheduling
	private let completionTrendService: any CompletionTrendServicing
	private let onboardingState: OnboardingState

	var onboardingCompletionToken: Int {
		onboardingState.completionToken
	}

	var scheduleRevision: Int {
		scheduleChanges.revision
	}

	// MARK: - Init

	init(container: DependencyContainer) {
		roomManager = container.resolve(RoomManager.self)!
		roomTaskManager = container.resolve(RoomTaskManager.self)!
		completedTaskManager = container.resolve(CompletedTaskManager.self)!
		activityHistory = container.resolve(GamificationHistoryStore.self)!
		skippedTaskManager = container.resolve(SkippedTaskManager.self)!
		cleaningScheduleCoordinator = container.resolve(CleaningScheduleCoordinator.self)!
		dailyScheduleLimitService = container.resolve(DailyScheduleLimitService.self)!
		scheduleReadService = container.resolve(ScheduleReadService.self)!
		scheduleChanges = container.resolve(ScheduleChangeTracker.self)!
		taskScheduleUpdateCoordinator = container.resolve(TaskScheduleUpdateCoordinator.self)!
		roomStructureScheduleCoordinator = container.resolve(RoomStructureScheduleCoordinator.self)!
		completionHistoryReadService = container.resolve(CompletionHistoryReadService.self)!
		completionReconciliationCoordinator = container.resolve(CompletionReconciliationCoordinator.self)!
		notificationScheduler = container.resolve(NotificationScheduling.self)!
		completionTrendService = container.resolve(CompletionTrendServicing.self)!
		onboardingState = container.resolve(OnboardingState.self)!
	}

	// MARK: - Room Manager

	func fetchAllRooms() throws -> [Room] {
		try roomManager.fetchAll()
	}

	func saveRoom(_ item: Room) throws {
		try roomStructureScheduleCoordinator.apply(.saveRoom(item), today: Date(), dailyLimit: dailyScheduleLimit())
	}

	func updateRoom(_ item: Room) throws {
		try roomStructureScheduleCoordinator.apply(.updateRoom(item), today: Date(), dailyLimit: dailyScheduleLimit())
	}

	func deleteRoom(_ item: Room) throws {
		try roomStructureScheduleCoordinator.apply(.deleteRoom(item.id), today: Date(), dailyLimit: dailyScheduleLimit())
	}

	func saveCustomRoom(name: String, icon: String) throws {
		let room = Room(
			name: name,
			kind: .customRoom,
			isCustom: true,
			customIcon: icon
		)
		try roomStructureScheduleCoordinator.apply(.saveRoom(room), today: Date(), dailyLimit: dailyScheduleLimit())
	}

	// MARK: - Room Task Manager

	func fetchAllRoomTasks() throws -> [RoomTask] {
		try roomTaskManager.fetchAll()
	}

	func fetchAllRoomTasks(for roomId: UUID) throws -> [RoomTask] {
		try roomTaskManager.fetchAll(for: roomId)
	}

	func saveRoomTask(_ item: RoomTask) throws {
		try roomStructureScheduleCoordinator.apply(.saveTask(item), today: Date(), dailyLimit: dailyScheduleLimit())
	}

	func deleteRoomTask(_ item: RoomTask) throws {
		try roomStructureScheduleCoordinator.apply(.deleteTask(item.id), today: Date(), dailyLimit: dailyScheduleLimit())
	}

	func updateRoomTask(_ item: RoomTask) throws {
		try taskScheduleUpdateCoordinator.update(item, today: Date(), dailyLimit: dailyScheduleLimit())
	}

	// MARK: - Schedule

	func fetchScheduleSnapshot(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot {
		try scheduleReadService.fetch(today: today, calendar: calendar)
	}

	func refreshSchedule(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
		try cleaningScheduleCoordinator.refresh(today: today, dailyLimit: dailyLimit)
	}

	func ensureScheduleCurrent(today: Date) throws {
		try cleaningScheduleCoordinator.ensureCurrent(today: today, dailyLimit: dailyScheduleLimit())
	}

	func shouldOfferFreshStart(today: Date) throws -> Bool {
		try cleaningScheduleCoordinator.shouldOfferFreshStart(
			lastActiveAt: scheduleActivity.lastActiveAt, today: today, dailyLimit: dailyScheduleLimit()
		)
	}

	func startFresh(today: Date) throws {
		try dailyScheduleLimitService.startFresh(today: today)
	}

	func recordScheduleActivity(at date: Date) {
		scheduleActivity.recordActivity(at: date)
	}

	func finishScheduleFreshStart(at date: Date) {
		scheduleActivity.finishFreshStart(at: date)
	}

	#if DEV || MOCK
		var hasPendingScheduleSimulation: Bool { scheduleActivity.hasPendingSimulation }

		func simulateScheduleAbsence(today: Date) throws -> Bool {
			guard let lastActiveAt = try cleaningScheduleCoordinator.simulateAbsence(
				today: today, dailyLimit: dailyScheduleLimit()
			) else { return false }
			scheduleActivity.simulateActivity(lastActiveAt: lastActiveAt)
			return true
		}
	#endif

	func dailyScheduleLimit() throws -> Int {
		try dailyScheduleLimitService.currentLimit()
	}

	func updateDailyScheduleLimit(_ dailyLimit: Int) throws -> Int {
		try dailyScheduleLimitService.update(dailyLimit, today: Date())
	}

	func completeScheduledTask(
		id: UUID,
		completedAt: Date,
		measuredDuration: Int? = nil
	) throws {
		try cleaningScheduleCoordinator.complete(
			scheduledTaskId: id,
			completedAt: completedAt,
			recordedAt: Date(),
			measuredDuration: measuredDuration
		)
	}

	func undoCompletion(
		id: UUID,
		historyOnlyCompletionID: UUID?,
		undoneAt: Date,
		dailyLimit: Int
	) throws {
		try cleaningScheduleCoordinator.undoCompletion(
			id: id,
			historyOnlyCompletionID: historyOnlyCompletionID,
			undoneAt: undoneAt,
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

	func moveScheduledTaskToTomorrow(id: UUID, at date: Date) throws {
		try cleaningScheduleCoordinator.moveToTomorrow(
			scheduledTaskId: id, at: date, dailyLimit: dailyScheduleLimit()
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
		try completionHistoryReadService.fetch(forRoomID: roomId, limit: limit, offset: offset)
	}

	func saveCompletedTask(_ item: CompletedTask) throws {
		try completionReconciliationCoordinator.record(item, recordedAt: Date())
	}

	func updateCompletedTask(_ item: CompletedTask) throws {
		try completionReconciliationCoordinator.edit(item, editedAt: Date())
	}

	func deleteCompletedTask(_ item: CompletedTask) throws {
		try cleaningScheduleCoordinator.deleteCompletion(item, deletedAt: Date(), dailyLimit: dailyScheduleLimit())
	}

	// MARK: - Home Activity

	func fetchHomeActivityStats(
		schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar
	) throws -> GamificationStats {
		try activityHistory.makeStats(schedule: schedule, now: now, calendar: calendar) {
			try completedTaskManager.fetchAll()
		}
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
