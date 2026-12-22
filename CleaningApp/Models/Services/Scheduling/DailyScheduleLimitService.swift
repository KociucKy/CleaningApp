import Foundation
import UserDefaultsKit

// MARK: - DailyScheduleLimitService

@MainActor
final class DailyScheduleLimitService {
    // MARK: - Properties

    private let coordinator: CleaningScheduleCoordinator
    private let transaction: LimitPlanTransactionManager
    private let store: any UserDefaultsStorable

    // MARK: - Init

    init(coordinator: CleaningScheduleCoordinator, transaction: LimitPlanTransactionManager,
         store: any UserDefaultsStorable = UserDefaultsStore.standard) {
        self.coordinator = coordinator
        self.transaction = transaction
        self.store = store
    }

    // MARK: - Methods

    func currentLimit() throws -> Int {
        try transaction.fetchSettings()?.dailyLimit ?? store.get(.dailyScheduleLimit)
    }

    @discardableResult
    func update(_ limit: Int, today: Date) throws -> Int {
        let updatedLimit = min(max(limit, 5), 120)
        let settings = try transaction.fetchSettings()
        guard updatedLimit != (settings?.dailyLimit ?? store.get(.dailyScheduleLimit)) else { return updatedLimit }
        let mutation = try coordinator.makeReplanMutation(today: today, dailyLimit: updatedLimit)
        try transaction.apply(
            settings: ScheduleSettings(dailyLimit: updatedLimit, freshStartDate: settings?.freshStartDate),
            schedule: mutation
        )
        return updatedLimit
    }

    func startFresh(today: Date) throws {
        let limit = try currentLimit()
        let mutation = try coordinator.makeFreshStartMutation(today: today, dailyLimit: limit)
        try transaction.apply(settings: ScheduleSettings(dailyLimit: limit, freshStartDate: today), schedule: mutation)
    }
}
