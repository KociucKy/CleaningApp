import Foundation

// MARK: - DevSettingsInteractor

@MainActor
protocol DevSettingsInteractor {
	#if DEV || MOCK
		func simulateScheduleAbsence(today: Date) throws -> Bool
	#endif
}

extension CoreInteractor: DevSettingsInteractor {}

#if DEV || MOCK
extension Notification.Name {
	static let devSettingsDidDismiss = Notification.Name("devSettingsDidDismiss")
}
#endif
