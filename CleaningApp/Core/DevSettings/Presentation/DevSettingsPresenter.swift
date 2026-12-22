import Foundation

// MARK: - DevSettingsPresenter

@Observable
@MainActor
final class DevSettingsPresenter {
	// MARK: - Properties

	private let interactor: any DevSettingsInteractor
	private let router: any DevSettingsRouter
	#if DEV || MOCK
		private(set) var scheduleSimulationError: LocalizedStringResource?
	#endif

	// MARK: - Init

	init(interactor: any DevSettingsInteractor, router: any DevSettingsRouter) {
		self.interactor = interactor
		self.router = router
	}

	// MARK: - Actions

	func dismiss() {
		router.dismissScreen()
	}

	func pushReviewKitDebugView() {
		router.presentReviewKitDebugView()
	}

	func pushUserDefaultsDebugView() {
		router.presentUserDefaultsDebugView()
	}

	func pushLocalNotificationDebugView() {
		router.presentLocalNotificationDebugView()
	}

	func pushDeviceDebugView() {
		router.presentDeviceDebugView()
	}

	#if DEV || MOCK
		func onSimulateScheduleAbsencePressed() {
			scheduleSimulationError = nil
			do {
				guard try interactor.simulateScheduleAbsence(today: Date()) else {
					scheduleSimulationError = "dev_settings.schedule_simulation.no_tasks"
					return
				}
				dismiss()
			} catch {
				scheduleSimulationError = "dev_settings.schedule_simulation.error"
			}
		}
	#endif
}
