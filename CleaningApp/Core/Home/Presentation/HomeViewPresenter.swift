import Foundation

// MARK: - HomeViewPresenter

@Observable
@MainActor
final class HomeViewPresenter {
	// MARK: - Types

	@MainActor
	enum EmptyState: Equatable {
		case needsSetup
		case restDay
	}

	// MARK: - Properties

	private(set) var today: Date = .now
	private(set) var todayScheduledTaskRows: [HomeScheduledTaskRow] = []
	private(set) var gamificationStats: GamificationStats?
	private(set) var isActivityUnavailable = false
	private(set) var completionCelebrationTrigger = 0
	private let interactor: any HomeInteractor
	private let router: any HomeRouter
	private let calendar: Calendar
	private var lastReadRevision: Int?
	private var hasConfiguredTasks: Bool?

	var onboardingCompletionToken: Int {
		interactor.onboardingCompletionToken
	}

	var scheduleRevision: Int {
		interactor.scheduleRevision
	}

	var completedTaskCount: Int {
		todayScheduledTaskRows.filter(\.isCompleted).count
	}

	var todayEstimatedMinutes: Int {
		todayScheduledTaskRows.reduce(0) { $0 + $1.duration }
	}

	var emptyState: EmptyState? {
		guard todayScheduledTaskRows.isEmpty, let hasConfiguredTasks else { return nil }
		return hasConfiguredTasks ? .restDay : .needsSetup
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

	// MARK: - Today

	func refreshToday(today: Date = .now) {
		do {
			try interactor.ensureScheduleCurrent(today: today)
			try loadToday(today)
		} catch {
			isActivityUnavailable = gamificationStats == nil
			router.showError(message: String(localized: .init(
				"schedule.error.refresh", defaultValue: "Could not load or update your schedule. Please try again."
			)))
		}
	}

	func refreshIfScheduleChanged(today: Date = .now) {
		guard lastReadRevision != scheduleRevision || !calendar.isDate(self.today, inSameDayAs: today) else { return }
		refreshToday(today: today)
	}

	// MARK: - Actions

	func onCompletionToggled(_ row: HomeScheduledTaskRow, at date: Date = .now) {
		guard calendar.isDate(today, inSameDayAs: date) else {
			refreshToday(today: date)
			return
		}
		guard todayScheduledTaskRows.contains(row) else { return }

		do {
			if row.isCompleted {
				try interactor.undoCompletion(
					id: row.id, historyOnlyCompletionID: row.historyOnlyCompletionID,
					undoneAt: date, dailyLimit: interactor.dailyScheduleLimit()
				)
			} else {
				try interactor.completeScheduledTask(id: row.id, completedAt: date, measuredDuration: nil)
			}
		} catch {
			let message = row.isCompleted ? String(localized: .init(
				"schedule.error.uncomplete", defaultValue: "The completion could not be undone. Please try again."
			)) : String(localized: .init(
				"schedule.error.complete", defaultValue: "The task could not be completed. Please try again."
			))
			router.showError(message: message)
			return
		}

		refreshAfterSavedChange(today: date)
		if !row.isCompleted,
		   todayScheduledTaskRows.contains(where: { $0.id == row.id }),
		   todayScheduledTaskRows.allSatisfy(\.isCompleted) {
			completionCelebrationTrigger += 1
		}
	}

	func onMoveToTomorrowTapped(_ row: HomeScheduledTaskRow, at date: Date = .now) {
		guard calendar.isDate(today, inSameDayAs: date) else {
			refreshToday(today: date)
			return
		}
		guard !row.isCompleted, todayScheduledTaskRows.contains(row) else { return }

		do {
			guard let tomorrow = calendar.dateInterval(of: .day, for: date)?.end else {
				throw CleaningScheduleCoordinatorError.couldNotCalculateSuccessorDate
			}
			try interactor.rescheduleScheduledTask(id: row.id, for: tomorrow, rescheduledAt: date)
		} catch {
			router.showError(message: CleaningScheduleCoordinatorError.rescheduleMessage(for: error))
			return
		}

		refreshAfterSavedChange(today: date)
	}

	func onSkipTaskTapped(_ row: HomeScheduledTaskRow, at date: Date = .now) {
		guard calendar.isDate(today, inSameDayAs: date) else {
			refreshToday(today: date)
			return
		}
		guard !row.isCompleted, todayScheduledTaskRows.contains(row) else { return }

		do {
			_ = try interactor.skipScheduledTask(id: row.id, skippedAt: date, dailyLimit: interactor.dailyScheduleLimit())
			refreshAfterSavedChange(today: date)
		} catch CleaningScheduleCoordinatorError.inconsistentSkipHistory {
			router.showError(message: String(localized: "schedule.error.inconsistent_skip"))
		} catch {
			router.showError(message: String(localized: "schedule.error.skip"))
		}
	}

	// MARK: - Private

	private func refreshAfterSavedChange(today: Date) {
		do {
			try loadToday(today)
		} catch {
			router.showError(message: String(localized: .init(
				"schedule.error.saved_refresh_failed",
				defaultValue: "Your change was saved, but the schedule could not be refreshed. Please try again."
			)))
		}
	}

	private func loadToday(_ date: Date) throws {
		let snapshot = try interactor.fetchScheduleSnapshot(today: date, calendar: calendar)
		todayScheduledTaskRows = snapshot.entries.compactMap { entry in
			guard calendar.isDate(entry.date, inSameDayAs: date),
			      entry.status == .planned || entry.status == .completed else { return nil }
			return HomeScheduledTaskRow(
				id: entry.id,
				name: entry.task.name,
				roomName: entry.room.name,
				duration: entry.task.learnedDuration ?? entry.task.estimatedDuration.rawValue,
				isCompleted: entry.status == .completed,
				historyOnlyCompletionID: entry.historyOnlyCompletionID
			)
		}
		today = date
		hasConfiguredTasks = snapshot.hasConfiguredTasks
		gamificationStats = (try? interactor.fetchAllCompletedTasks()).map {
			GamificationService.makeStats(completions: $0, schedule: snapshot, now: date, calendar: calendar)
		}
		isActivityUnavailable = gamificationStats == nil
		lastReadRevision = isActivityUnavailable ? nil : scheduleRevision
	}
}
