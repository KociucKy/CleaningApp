import Foundation
import NavigationKit

// MARK: - SettingsInteractor

@MainActor
protocol SettingsInteractor {
	func dailyScheduleLimit() throws -> Int
	func updateDailyScheduleLimit(_ dailyLimit: Int) throws -> Int
}

extension CoreInteractor: SettingsInteractor {}
