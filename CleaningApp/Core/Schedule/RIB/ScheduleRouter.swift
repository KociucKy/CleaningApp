import Foundation

@MainActor
protocol ScheduleRouter {
	func showError(message: String)
	func presentScheduleTaskRescheduleSheet(
		task: ScheduleTaskRow,
		onReschedule: @escaping (Date) -> String?
	)
}

extension CoreRouter: ScheduleRouter {}
