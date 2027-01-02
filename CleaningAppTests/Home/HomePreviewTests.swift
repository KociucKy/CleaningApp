import Testing
@testable import CleaningApp

#if DEBUG || DEV || MOCK

	// MARK: - HomePreviewTests

	@Suite(.tags(.home))
	@MainActor
	struct HomePreviewTests {
		@Test func emptyScenariosShowDistinctStates() {
			let setup = presenter(for: .setupNeeded)
			let rooms = presenter(for: .roomsWithoutTasks)
			let rest = presenter(for: .restDay)

			#expect(setup.emptyState == .needsSetup)
			#expect(rooms.emptyState == .needsSetup)
			#expect(rest.emptyState == .restDay)
			#expect(rest.scheduleLoadError == nil)
		}

		@Test func taskScenariosShowExpectedProgress() {
			let first = presenter(for: .firstTask)
			let inProgress = presenter(for: .inProgress)
			let last = presenter(for: .lastTask)
			let many = presenter(for: .manyTasks)
			let completed = presenter(for: .allCompleted)

			#expect(first.completedTaskCount == 0)
			#expect(first.nextTask != nil)
			#expect(first.otherRemainingTaskCount == 0)
			#expect(inProgress.completedTaskCount == 1)
			#expect(inProgress.otherRemainingTaskCount == 1)
			#expect(last.completedTaskCount == 2)
			#expect(last.nextTask != nil)
			#expect(last.otherRemainingTaskCount == 0)
			#expect(many.todayScheduledTaskRows.count == 12)
			#expect(many.completedTaskCount == 4)
			#expect(many.otherRemainingTaskCount == 7)
			#expect(completed.completedTaskCount == 3)
			#expect(completed.nextTask == nil)
			#expect(completed.remainingMinutes == 0)
		}

		@Test func activityAndFailureScenariosRemainIndependent() throws {
			let history = presenter(for: .activityHistory)
			let scheduleError = presenter(for: .scheduleError)
			let activityError = presenter(for: .activityUnavailable)
			let stats = try #require(history.gamificationStats)

			#expect(stats.currentStreak > 1)
			#expect(stats.activityData.values.contains { $0 > 0 })
			#expect(!stats.mostCompletedTasks.isEmpty)
			#expect(scheduleError.scheduleLoadError != nil)
			#expect(!scheduleError.areTaskActionsEnabled)
			#expect(activityError.scheduleLoadError == nil)
			#expect(activityError.isActivityUnavailable)
			#expect(activityError.areTaskActionsEnabled)
		}

		private func presenter(for scenario: HomePreviewData.Scenario) -> HomeViewPresenter {
			let presenter = HomeViewPresenter(interactor: HomePreviewData.interactor(for: scenario), router: PreviewRouter())
			presenter.refreshToday()
			return presenter
		}
	}

	// MARK: - PreviewRouter

	@MainActor
	private struct PreviewRouter: HomeRouter {
		func dismissScreen() {}
		func presentDevSettings() {}
		func showRooms() {}
		func showSchedule() {}
		func showError(message _: String) {}
	}
#endif
