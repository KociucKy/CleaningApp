import Foundation
import SwiftUI

@Observable
@MainActor
final class SchedulePresenter {
	// MARK: - Properties

	private let interactor: any ScheduleInteractor
	private let router: any ScheduleRouter
	private var lastReadRevision: Int?
	private var displayedDate: Date?
	var selectedDay: ScheduleWeekday? = .monday
	private(set) var tasksByWeekday: [ScheduleWeekday: [ScheduleTaskRow]] = [:]
	private(set) var currentWeekday: ScheduleWeekday = .monday
	private(set) var scheduleLoadError: String?

	var scheduleRevision: Int { interactor.scheduleRevision }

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
			let snapshot = try interactor.fetchScheduleSnapshot(today: today, calendar: calendar)
			currentWeekday = ScheduleWeekday(date: calendar.startOfDay(for: today), calendar: calendar)
			tasksByWeekday = snapshot.entries.reduce(into: [:]) { result, entry in
				let day = ScheduleWeekday(date: entry.date, calendar: calendar)
				result[day, default: []].append(ScheduleTaskRow(
					id: entry.id, name: entry.task.name, roomName: entry.room.name, scheduledDate: entry.date,
					duration: entry.task.learnedDuration ?? entry.task.estimatedDuration.rawValue,
					symbolName: entry.room.customIcon ?? entry.room.kind.symbolName, status: entry.status,
					canUndoReschedule: entry.canUndoReschedule, isBacklog: entry.isBacklog,
					historyOnlyCompletionID: entry.historyOnlyCompletionID
				))
			}
			scheduleLoadError = nil
			lastReadRevision = interactor.scheduleRevision
			return snapshot.hasUpcomingPlannedTasks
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

	func refreshSchedule(today: Date = Date(), resetSelection: Bool = false, calendar: Calendar = .current) {
		let dayChanged = displayedDate.map { !calendar.isDate($0, inSameDayAs: today) } ?? true
		ensureSchedule(today: today, calendar: calendar)
		guard scheduleLoadError == nil else { return }
		if resetSelection || dayChanged { selectedDay = currentWeekday }
		displayedDate = today
	}

	func refreshIfChanged(today: Date, calendar: Calendar = .current) {
		guard lastReadRevision != scheduleRevision else { return }
		ensureSchedule(today: today, calendar: calendar)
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
		let taskCount = String.localizedStringWithFormat(
			String(localized: "schedule.summary.task_count"),
			Int64(activeTaskCount)
		)

		return ScheduleDaySummary(
			weekdayName: day.name,
			completionText: String(localized: .init(
				"schedule.summary.completion",
				defaultValue: "\(completedTaskCount)/\(activeTaskCount)"
			)),
				taskDescription: String(localized: .init(
					"schedule.summary.task_details",
					defaultValue: "\(taskCount) • \(totalMinutes) min planned"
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
			try interactor.undoCompletion(
				id: task.id,
				historyOnlyCompletionID: task.historyOnlyCompletionID,
				undoneAt: uncompletedAt,
				dailyLimit: interactor.dailyScheduleLimit()
			)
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

	func onRescheduleTaskTapped(_ task: ScheduleTaskRow) {
		router.presentScheduleTaskRescheduleSheet(task: task) { [weak self] scheduledDate in
			withAnimation(.snappy) {
				self?.reschedule(task, for: scheduledDate)
			}
		}
	}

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

}
