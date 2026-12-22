import Foundation

// MARK: - AddCustomTaskSheetRouter

@MainActor
protocol AddCustomTaskSheetRouter {
	func dismissScreen()
	func showError(message: String)
}

extension CoreRouter: AddCustomTaskSheetRouter {}
