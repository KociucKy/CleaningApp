import Foundation

@Observable
@MainActor
final class SchedulePresenter {
	// MARK: - Properties

	private let interactor: any ScheduleInteractor
	private let router: any ScheduleRouter
	private(set) var tasksByWeekday: [ScheduleWeekday: [ScheduleTaskRow]] = [:]
	private(set) var currentWeekday: ScheduleWeekday = .monday
	private(set) var scheduleLoadError: String?

	// MARK: - Init

	init(
		interactor: any ScheduleInteractor,
		router: any ScheduleRouter
	) {
		self.interactor = interactor
		self.router = router
	}

	// MARK: - Methods

	@discardableResult
	func fetchSchedule(today: Date, calendar: Calendar = .current) -> Bool? {
		do {
			let rooms = try interactor.fetchAllRooms()
			let tasks = try interactor.fetchAllRoomTasks()
				let scheduledTasks = try interactor.fetchAllScheduledTasks()
				let startDate = calendar.startOfDay(for: today)
				guard let currentWeek = currentWeek(containing: startDate, calendar: calendar) else {
					scheduleLoadError = loadErrorMessage
					return nil
				}
				let completedIDs = scheduledTasks.filter {
					$0.status == .completed && $0.scheduledDate >= currentWeek.start && $0.scheduledDate < currentWeek.end
				}.map(\.id)
				let completedTasks = try interactor.fetchScheduleCompletions(
					from: currentWeek.start, until: currentWeek.end, occurrenceIDs: completedIDs
				)
				currentWeekday = ScheduleWeekday(date: startDate, calendar: calendar)
			tasksByWeekday = makeTasksByWeekday(
				rooms: rooms,
				tasks: tasks,
				scheduledTasks: scheduledTasks,
					completedTasks: completedTasks,
					backlogIDs: Set(interactor.backlogOccurrences(in: scheduledTasks).map(\.id)),
					week: currentWeek,
				calendar: calendar
			)
			scheduleLoadError = nil

			return scheduledTasks.contains { scheduledTask in
				scheduledTask.status == .planned
					&& scheduledTask.scheduledDate >= startDate
					&& scheduledTask.scheduledDate < currentWeek.end
			}
		} catch {
			scheduleLoadError = loadErrorMessage
			return nil
		}
	}

	func ensureSchedule(today: Date, calendar: Calendar = .current) {
		do {
			try interactor.ensureScheduleCurrent(today: today)
		} catch {
			if fetchSchedule(today: today, calendar: calendar) != nil { showRefreshError() }
			return
		}
		fetchSchedule(today: today, calendar: calendar)
	}

	private var loadErrorMessage: String {
		String(localized: .init(
			"schedule.error.refresh", defaultValue: "Could not load or update your schedule. Please try again."
		))
	}

	private func refreshAfterSavedChange(today: Date) {
		guard fetchSchedule(today: today) == nil else { return }
		scheduleLoadError = String(localized: .init(
			"schedule.error.saved_refresh_failed",
			defaultValue: "Your change was saved, but the schedule could not be refreshed. Please try again."
		))
	}

	private func showRefreshError() {
		router.showError(message: String(localized: .init(
			"schedule.error.refresh", defaultValue: "Could not load or update your schedule. Please try again."
		)))
	}

	func tasks(for day: ScheduleWeekday) -> [ScheduleTaskRow] {
		tasksByWeekday[day] ?? []
	}

	func isReadOnly(_ day: ScheduleWeekday) -> Bool {
		day.rawValue < currentWeekday.rawValue
	}

	func summary(for day: ScheduleWeekday) -> ScheduleDaySummary {
		let tasks = tasks(for: day)
		let activeTasks = tasks.filter {
			$0.status == .planned || $0.status == .completed
		}
		let completedTaskCount = activeTasks.filter { $0.status == .completed }.count
		let activeTaskCount = activeTasks.count
		let totalMinutes = activeTasks.reduce(0) { $0 + $1.duration }

		return ScheduleDaySummary(
			weekdayName: day.name,
			completionText: String(localized: .init(
				"schedule.summary.completion",
				defaultValue: "\(completedTaskCount)/\(activeTaskCount)"
			)),
				taskDescription: String(localized: .init(
					"schedule.summary.task_details",
					defaultValue: "\(activeTaskCount) tasks • \(totalMinutes) min planned"
				)),
			completedTaskCount: completedTaskCount,
			progressTotal: activeTaskCount,
			showsEmptyState: tasks.isEmpty
		)
	}

	func complete(_ task: ScheduleTaskRow, completedAt: Date = Date()) {
		guard task.status == .planned else {
			return
		}

		do {
			try interactor.completeScheduledTask(
				id: task.id,
				completedAt: completedAt,
				measuredDuration: nil
			)
			refreshAfterSavedChange(today: completedAt)
			} catch {
				router.showError(message: String(localized: .init(
					"schedule.error.complete",
					defaultValue: "The task could not be completed. Please try again."
				)))
			}
	}

	func uncomplete(_ task: ScheduleTaskRow, uncompletedAt: Date = Date()) {
		guard task.status == .completed else {
			return
		}

		do {
			if let completionID = task.historyOnlyCompletionID {
				try interactor.deleteHistoryOnlyCompletion(id: completionID)
			} else {
				_ = try interactor.uncompleteScheduledTask(
					id: task.id,
					uncompletedAt: uncompletedAt,
					dailyLimit: interactor.dailyScheduleLimit()
				)
			}
			refreshAfterSavedChange(today: uncompletedAt)
			} catch {
				router.showError(message: String(localized: .init(
					"schedule.error.uncomplete",
					defaultValue: "The completion could not be undone. Please try again."
				)))
			}
	}

	func skip(_ task: ScheduleTaskRow, skippedAt: Date = Date()) {
		guard task.status == .planned else {
			return
		}

		do {
			_ = try interactor.skipScheduledTask(
				id: task.id,
				skippedAt: skippedAt,
				dailyLimit: interactor.dailyScheduleLimit()
			)
			refreshAfterSavedChange(today: skippedAt)
		} catch CleaningScheduleCoordinatorError.inconsistentSkipHistory {
			router.showError(message: String(localized: .init(
				"schedule.error.inconsistent_skip",
				defaultValue: "This task has inconsistent skip history. Your schedule was not changed."
			)))
		} catch {
			router.showError(message: String(localized: .init(
				"schedule.error.skip",
				defaultValue: "The task could not be skipped. Please try again."
			)))
		}
	}

	@discardableResult
	func reschedule(
		_ task: ScheduleTaskRow,
		for scheduledDate: Date,
		rescheduledAt: Date = Date()
	) -> String? {
		guard task.status == .planned else {
			return String(localized: .init(
				"schedule.error.reschedule_unavailable",
				defaultValue: "This task is no longer available to reschedule."
			))
		}

		do {
			try interactor.rescheduleScheduledTask(
				id: task.id,
				for: scheduledDate,
				rescheduledAt: rescheduledAt
			)
			refreshAfterSavedChange(today: rescheduledAt)
			return nil
		} catch {
			return rescheduleErrorMessage(error)
		}
	}

	private func rescheduleErrorMessage(_ error: Error) -> String {
		switch error as? CleaningScheduleCoordinatorError {
		case .rescheduleDateInPast:
			String(localized: .init("schedule.error.reschedule_past", defaultValue: "Choose today or a future date."))
		case .rescheduleDateMatchesOriginalDate:
			String(localized: .init("schedule.error.reschedule_same_day", defaultValue: "Choose a different date."))
		case .rescheduleDuplicateTask:
			String(localized: .init(
				"schedule.error.reschedule_duplicate",
				defaultValue: "This task is already planned or completed on that day. Choose another date."
			))
		case .rescheduleDailyLimitExceeded:
			String(localized: .init(
				"schedule.error.reschedule_capacity",
				defaultValue: "This task does not fit within that day’s time limit. Choose another date."
			))
		default:
			String(localized: .init(
				"schedule.error.reschedule_failed",
				defaultValue: "The task could not be rescheduled. Please try again."
			))
		}
	}

	func undoReschedule(_ task: ScheduleTaskRow, restoredAt: Date = Date()) {
		guard task.canUndoReschedule else {
			return
		}

		do {
			try interactor.undoRescheduleScheduledTask(id: task.id, restoredAt: restoredAt)
			refreshAfterSavedChange(today: restoredAt)
		} catch {
			router.showError(message: String(localized: .init(
				"schedule.error.undo_reschedule",
				defaultValue: "The reschedule could not be undone. Please try again."
			)))
		}
	}

	func undoSkip(_ task: ScheduleTaskRow, restoredAt: Date = Date()) {
		guard task.status == .skipped else {
			return
		}

		do {
			try interactor.undoSkipScheduledTask(id: task.id, restoredAt: restoredAt)
			refreshAfterSavedChange(today: restoredAt)
			} catch CleaningScheduleCoordinatorError.inconsistentSkipHistory,
			        CleaningScheduleCoordinatorError.skippedTaskHistoryNotFound {
				router.showError(message: String(localized: .init(
					"schedule.error.inconsistent_skip",
					defaultValue: "This task has inconsistent skip history. Your schedule was not changed."
				)))
			} catch CleaningScheduleCoordinatorError.skipSuccessorAlreadyHandled {
				router.showError(message: String(localized: .init(
					"schedule.error.undo_skip_handled",
					defaultValue: "This task cannot be restored because its replacement was already completed or skipped."
				)))
			} catch {
				router.showError(message: String(localized: .init(
					"schedule.error.undo_skip",
					defaultValue: "The skipped task could not be restored. Please try again."
				)))
			}
	}

	// MARK: - Private

	private func currentWeek(containing date: Date, calendar: Calendar) -> DateInterval? {
		var mondayFirstCalendar = calendar
		mondayFirstCalendar.firstWeekday = 2

		return mondayFirstCalendar.dateInterval(of: .weekOfYear, for: date)
	}

	private func makeTasksByWeekday(
		rooms: [Room],
		tasks: [RoomTask],
		scheduledTasks: [ScheduledTask],
		completedTasks: [CompletedTask],
		backlogIDs: Set<UUID>,
		week: DateInterval,
		calendar: Calendar
	) -> [ScheduleWeekday: [ScheduleTaskRow]] {
		let roomsByID = Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, $0) })
		let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
		let sourceOccurrenceIDsWithPlannedSuccessors = Set(
			scheduledTasks
				.filter { $0.status == .planned }
				.compactMap(\.sourceOccurrenceId)
		)
		let sourceIDsWithSuccessors = Set(
			scheduledTasks.filter { $0.status != .cancelled }.compactMap(\.sourceOccurrenceId)
		)
		let completionByOccurrenceID = Dictionary(
			completedTasks.compactMap { completion in
				completion.scheduledTaskId.map { ($0, completion) }
			},
			uniquingKeysWith: { first, second in
				first.completedAt <= second.completedAt ? first : second
			}
		)

		var result = scheduledTasks.reduce(into: [ScheduleWeekday: [ScheduleTaskRow]]()) { result, occurrence in
			let isCarriedQuotaMarker = occurrence.status == .postponed && occurrence.sourceOccurrenceId == nil
				&& calendar.startOfDay(for: occurrence.originalScheduledDate)
					< calendar.startOfDay(for: occurrence.scheduledDate)
				&& sourceIDsWithSuccessors.contains(occurrence.id)
			let completion = completionByOccurrenceID[occurrence.id]
			let displayDate = occurrence.status == .completed && completion?.taskId == occurrence.taskId
				? completion?.completedAt ?? occurrence.scheduledDate : occurrence.scheduledDate
				guard occurrence.status != .cancelled, !isCarriedQuotaMarker,
					displayDate >= week.start, displayDate < week.end,
				let task = tasksByID[occurrence.taskId],
				let room = roomsByID[task.roomId]
			else {
				return
			}

			let weekday = ScheduleWeekday(date: displayDate, calendar: calendar)
			result[weekday, default: []].append(
				ScheduleTaskRow(
					id: occurrence.id,
					name: task.name,
					roomName: room.name,
					scheduledDate: displayDate,
					duration: task.learnedDuration ?? task.estimatedDuration.rawValue,
					symbolName: room.customIcon ?? room.kind.symbolName,
					status: occurrence.status,
					canUndoReschedule: occurrence.status == .postponed
							&& sourceOccurrenceIDsWithPlannedSuccessors.contains(occurrence.id),
						isBacklog: backlogIDs.contains(occurrence.id)
				)
			)
		}
		let scheduledIDs = Set(scheduledTasks.map(\.id))
		for completion in completedTasks {
			guard completion.scheduledTaskId.map({ !scheduledIDs.contains($0) }) ?? true,
				  completion.completedAt >= week.start, completion.completedAt < week.end,
				  let task = tasksByID[completion.taskId],
				  let room = roomsByID[task.roomId] else { continue }
			let weekday = ScheduleWeekday(date: completion.completedAt, calendar: calendar)
			result[weekday, default: []].append(ScheduleTaskRow(
				id: completion.id,
				name: task.name,
				roomName: room.name,
				scheduledDate: completion.completedAt,
				duration: task.learnedDuration ?? task.estimatedDuration.rawValue,
				symbolName: room.customIcon ?? room.kind.symbolName,
				status: .completed,
				historyOnlyCompletionID: completion.id
			))
		}
		return result
	}
}
