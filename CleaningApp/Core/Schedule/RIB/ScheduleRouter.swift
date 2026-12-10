import Foundation

@MainActor
protocol ScheduleRouter {
	func showError(message: String)
}

extension CoreRouter: ScheduleRouter {}
