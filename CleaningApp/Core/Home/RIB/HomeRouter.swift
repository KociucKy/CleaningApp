import Foundation
import NavigationKit

// MARK: - HomeRouter

@MainActor
protocol HomeRouter {
	func dismissScreen()
	func presentDevSettings()
	func showError(message: String)
}

extension CoreRouter: HomeRouter {}
