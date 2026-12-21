import Foundation
@testable import CleaningApp

// MARK: - CleaningScheduleCoordinator Test Initialization

@MainActor
extension CleaningScheduleCoordinator {
    convenience init(
        roomTaskManager: RoomTaskManager,
        scheduledTaskManager: ScheduledTaskManager,
        completedTaskManager: CompletedTaskManager,
        skippedTaskManager: SkippedTaskManager,
        completionTransaction: CompletionTransactionManager,
        skipTransaction: SkipTransactionManager,
        schedulingService: SchedulingService = SchedulingService(),
        calendar: Calendar = .current
    ) {
        let service = CompletionReconciliationCoordinator(
            roomTaskManager: roomTaskManager, scheduledTaskManager: scheduledTaskManager,
            completedTaskManager: completedTaskManager, skippedTaskManager: skippedTaskManager,
            completionTransaction: completionTransaction, schedulingService: schedulingService, calendar: calendar
        )
        self.init(roomTaskManager: roomTaskManager, scheduledTaskManager: scheduledTaskManager,
                  completedTaskManager: completedTaskManager, skippedTaskManager: skippedTaskManager,
                  completionCoordinator: service, skipTransaction: skipTransaction,
                  schedulingService: schedulingService, calendar: calendar)
    }

    convenience init(
        roomTaskManager: RoomTaskManager,
        scheduledTaskManager: ScheduledTaskManager,
        completedRepository: MockCompletedTaskRepository,
        skippedTaskManager: SkippedTaskManager,
        schedulingService: SchedulingService = SchedulingService(),
        calendar: Calendar = .current
    ) {
        guard let scheduledRepository = scheduledTaskManager.mockRepository,
              let skippedRepository = skippedTaskManager.mockRepository else {
            preconditionFailure("Tests must use matching mock repositories")
        }
        self.init(
            roomTaskManager: roomTaskManager,
            scheduledTaskManager: scheduledTaskManager,
            completedTaskManager: CompletedTaskManager(repository: completedRepository),
            skippedTaskManager: skippedTaskManager,
            completionTransaction: CompletionTransactionManager(repository: MockCompletionTransactionRepository(
                scheduledRepository: scheduledRepository,
                completedRepository: completedRepository
            )),
            skipTransaction: SkipTransactionManager(repository: MockSkipTransactionRepository(
                scheduledRepository: scheduledRepository,
                skippedRepository: skippedRepository
            )),
            schedulingService: schedulingService,
            calendar: calendar
        )
    }
}
