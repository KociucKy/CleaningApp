import Foundation
import NavigationKit

// MARK: - SettingsRouter

@MainActor
protocol SettingsRouter {
	func dismissScreen()
	func showError(message: String)
}

extension CoreRouter: SettingsRouter {}
