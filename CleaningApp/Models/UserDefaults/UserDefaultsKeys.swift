import Foundation
import UserDefaultsKit

extension UserDefaultsKey where Value == Bool {
	static let showOnboarding = UserDefaultsKey("showOnboarding", defaultValue: true)
}

extension UserDefaultsKey where Value == Int {
	static let dailyScheduleLimit = UserDefaultsKey("dailyScheduleLimit", defaultValue: 30)
}

extension UserDefaultsKey where Value == Date? {
	static let lastActiveAt = UserDefaultsKey("lastActiveAt", defaultValue: nil)

	#if DEV || MOCK
		static let simulatedScheduleLastActiveAt = UserDefaultsKey("simulatedScheduleLastActiveAt", defaultValue: nil)
	#endif
}

extension UserDefaultsKey where Value == Date {
	static let notificationTime = UserDefaultsKey("notificationTime", defaultValue: {
		var components = DateComponents()
		components.hour = 9
		components.minute = 0
		return Calendar.current.date(from: components) ?? Date()
	}())
}
