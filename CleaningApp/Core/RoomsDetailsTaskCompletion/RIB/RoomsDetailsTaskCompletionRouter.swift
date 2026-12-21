import Foundation

@MainActor
protocol RoomsDetailsTaskCompletionRouter {
	func dismissScreen()
	func showError(message: String)
}

extension CoreRouter: RoomsDetailsTaskCompletionRouter {}
