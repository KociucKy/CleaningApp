import Foundation
import NavigationKit

// MARK: - HomeRouter

@MainActor
protocol HomeRouter {
	func dismissScreen()
	func presentDevSettings()
	func showRooms()
	func showError(message: String)
}

extension CoreRouter: HomeRouter {}
