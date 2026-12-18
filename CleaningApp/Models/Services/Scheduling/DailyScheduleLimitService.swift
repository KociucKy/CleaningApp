import Foundation
import UserDefaultsKit

// MARK: - DailyScheduleLimitService

@MainActor
final class DailyScheduleLimitService {
    // MARK: - Properties

    private let coordinator: CleaningScheduleCoordinator
    private let store: any UserDefaultsStorable

    // MARK: - Init

    init(coordinator: CleaningScheduleCoordinator, store: any UserDefaultsStorable = UserDefaultsStore.standard) {
        self.coordinator = coordinator
        self.store = store
    }

    // MARK: - Methods

    func currentLimit() -> Int {
        store.get(.dailyScheduleLimit)
    }

    func update(_ limit: Int, today: Date) throws {
        let updatedLimit = min(max(limit, 5), 120)
        guard updatedLimit != currentLimit() else { return }
        try coordinator.replan(today: today, dailyLimit: updatedLimit)
        store.set(updatedLimit, for: .dailyScheduleLimit)
    }
}
