import Foundation

// MARK: - HomeViewPresenter

@Observable
@MainActor
final class HomeViewPresenter {
	// MARK: - Properties

	private(set) var rooms: [Room] = []
	private(set) var tasks: [RoomTask] = []
	private(set) var scheduledTasks: [ScheduledTask] = []
	private(set) var scheduledTaskRows: [HomeScheduledTaskRow] = []
	private(set) var backlogOccurrenceIDs: Set<UUID> = []
	private(set) var today: Date = .now
	private(set) var todayScheduledTaskRows: [HomeScheduledTaskRow] = []
	private let interactor: any HomeInteractor
	private let router: any HomeRouter
	private let calendar: Calendar
	private var lastReadRevision: Int?

	var onboardingCompletionToken: Int {
		interactor.onboardingCompletionToken
	}

	var scheduleRevision: Int {
		interactor.scheduleRevision
	}

	var plannedScheduledTaskCount: Int {
		scheduledTasks.filter { $0.status == .planned }.count
	}

	var backlogScheduledTaskCount: Int {
		backlogScheduledTaskRows.count
	}

	var plannedScheduledTaskRows: [HomeScheduledTaskRow] {
		scheduledTaskRows.filter { $0.status == .planned }
	}

	var backlogScheduledTaskRows: [HomeScheduledTaskRow] {
		scheduledTaskRows.filter { backlogOccurrenceIDs.contains($0.id) }
	}

	var todayEstimatedMinutes: Int {
		todayScheduledTaskRows.reduce(0) { $0 + $1.duration }
	}

	// MARK: - Init

	init(interactor: any HomeInteractor, router: any HomeRouter, calendar: Calendar = .autoupdatingCurrent) {
		self.interactor = interactor
		self.router = router
		self.calendar = calendar
	}

	// MARK: - Dev Settings

	func showDevSettings() {
		router.presentDevSettings()
	}

	// MARK: - Rooms

	func fetchAllRooms(today: Date = Date()) {
		do {
			try interactor.ensureScheduleCurrent(today: today)
			let rooms = try interactor.fetchAllRooms()
			let tasks = try interactor.fetchAllRoomTasks()
			let scheduledTasks = try interactor.fetchAllScheduledTasks()
			self.rooms = rooms
			self.tasks = tasks
			self.scheduledTasks = scheduledTasks
			backlogOccurrenceIDs = Set(interactor.activeBacklogOccurrences(in: scheduledTasks, asOf: today).map(\.id))
			scheduledTaskRows = makeScheduledTaskRows(rooms: rooms, tasks: tasks, scheduledTasks: scheduledTasks)
			self.today = today
			todayScheduledTaskRows = plannedScheduledTaskRows.filter {
				calendar.isDate($0.scheduledDate, inSameDayAs: today)
			}
			lastReadRevision = scheduleRevision
		} catch {
			router.showError(message: String(localized: .init(
				"schedule.error.refresh", defaultValue: "Could not load or update your schedule. Please try again."
			)))
		}
	}

	func refreshIfScheduleChanged(today: Date = .now) {
		guard lastReadRevision != scheduleRevision || !calendar.isDate(self.today, inSameDayAs: today) else { return }
		fetchAllRooms(today: today)
	}

	// MARK: - Private

	private func makeScheduledTaskRows(
		rooms: [Room],
		tasks: [RoomTask],
		scheduledTasks: [ScheduledTask]
	) -> [HomeScheduledTaskRow] {
		let roomsByID = Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, $0) })
		let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })

		return scheduledTasks.compactMap { scheduledTask in
			guard let task = tasksByID[scheduledTask.taskId] else {
				return nil
			}

			return HomeScheduledTaskRow(
				id: scheduledTask.id,
				name: task.name,
				roomName: roomsByID[task.roomId]?.name,
				scheduledDate: scheduledTask.scheduledDate,
				duration: task.learnedDuration ?? task.estimatedDuration.rawValue,
				status: scheduledTask.status
			)
		}
	}
}
