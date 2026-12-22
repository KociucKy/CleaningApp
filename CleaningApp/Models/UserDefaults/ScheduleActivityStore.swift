import Foundation
import UserDefaultsKit

// MARK: - ScheduleActivityStore

@MainActor
struct ScheduleActivityStore {
    // MARK: - Properties

    private let defaults: any UserDefaultsStorable

    var lastActiveAt: Date? {
        #if DEV || MOCK
        defaults.get(.simulatedScheduleLastActiveAt) ?? defaults.get(.lastActiveAt)
        #else
        defaults.get(.lastActiveAt)
        #endif
    }

    #if DEV || MOCK
    var hasPendingSimulation: Bool {
        defaults.get(.simulatedScheduleLastActiveAt) != nil
    }
    #endif

    // MARK: - Init

    init(defaults: any UserDefaultsStorable = UserDefaultsStore.standard) {
        self.defaults = defaults
    }

    // MARK: - Methods

    func recordActivity(at date: Date) {
        defaults.set(date, for: .lastActiveAt)
    }

    func finishFreshStart(at date: Date) {
        #if DEV || MOCK
        if hasPendingSimulation {
            defaults.set(nil, for: .simulatedScheduleLastActiveAt)
        }
        #endif
        recordActivity(at: date)
    }

    #if DEV || MOCK
    func simulateActivity(lastActiveAt: Date) {
        defaults.set(lastActiveAt, for: .simulatedScheduleLastActiveAt)
    }
    #endif
}
