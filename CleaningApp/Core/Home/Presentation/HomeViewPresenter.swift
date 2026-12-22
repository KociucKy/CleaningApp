import Foundation

// MARK: - HomePresenter

@Observable
@MainActor
final class HomeViewPresenter {
	// MARK: - Properties

	private(set) var rooms: [Room] = []
	private(set) var tasks: [RoomTask] = []
	private(set) var scheduledTasks: [ScheduledTask] = []
	private(set) var scheduledTaskRows: [HomeScheduledTaskRow] = []
	private(set) var backlogOccurrenceIDs: Set<UUID> = []
	private let interactor: any HomeInteractor
	private let router: any HomeRouter
	private var lastReadRevision: Int?

	var onboardingCompletionToken: Int {
		interactor.onboardingCompletionToken
	}

	var scheduleRevision: Int { interactor.scheduleRevision }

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

	// MARK: - Init

	init(interactor: any HomeInteractor, router: any HomeRouter) {
		self.interactor = interactor
		self.router = router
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
			scheduledTaskRows = makeScheduledTaskRows(tasks: tasks, scheduledTasks: scheduledTasks)
			lastReadRevision = scheduleRevision
		} catch {
			router.showError(message: String(localized: .init(
				"schedule.error.refresh", defaultValue: "Could not load or update your schedule. Please try again."
			)))
		}
	}

	func refreshIfScheduleChanged() {
		guard lastReadRevision != scheduleRevision else { return }
		fetchAllRooms()
	}

	// MARK: - Private

	private func makeScheduledTaskRows(
		tasks: [RoomTask],
		scheduledTasks: [ScheduledTask]
	) -> [HomeScheduledTaskRow] {
		let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })

		return scheduledTasks.compactMap { scheduledTask in
			guard let task = tasksByID[scheduledTask.taskId] else {
				return nil
			}

			return HomeScheduledTaskRow(
				id: scheduledTask.id,
				name: task.name,
				duration: task.learnedDuration ?? task.estimatedDuration.rawValue,
				status: scheduledTask.status
			)
		}
	}
}
