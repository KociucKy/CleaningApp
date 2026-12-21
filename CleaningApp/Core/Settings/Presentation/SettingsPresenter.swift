import Foundation

// MARK: - SettingsPresenter

@Observable
@MainActor
final class SettingsPresenter {
	// MARK: - Properties

	private let interactor: any SettingsInteractor
	private let router: any SettingsRouter
	private(set) var dailyScheduleLimit = 30
	private(set) var hasLoadedScheduleLimit = false
	private(set) var scheduleLimitLoadFailed = false

	// MARK: - Init

	init(interactor: any SettingsInteractor, router: any SettingsRouter) {
		self.interactor = interactor
		self.router = router
	}

	// MARK: - Methods

	func fetchSettings() {
		do {
			dailyScheduleLimit = try interactor.dailyScheduleLimit()
			hasLoadedScheduleLimit = true
			scheduleLimitLoadFailed = false
		} catch {
			hasLoadedScheduleLimit = false
			scheduleLimitLoadFailed = true
		}
	}

	func updateDailyScheduleLimit(_ dailyLimit: Int) {
		guard hasLoadedScheduleLimit else { return }
		do {
			self.dailyScheduleLimit = try interactor.updateDailyScheduleLimit(dailyLimit)
		} catch {
			router.showError(message: String(localized: .init(
				"settings.schedule.update_failed",
				defaultValue: "The daily limit could not be updated. Please try again."
			)))
		}
	}
}
