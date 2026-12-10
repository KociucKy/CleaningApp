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
        schedulingService: SchedulingService = SchedulingService(),
        calendar: Calendar = .current
    ) {
        guard let scheduledRepository = scheduledTaskManager.mockRepository,
              let completedRepository = completedTaskManager.mockRepository else {
            preconditionFailure("Tests must use matching mock repositories")
        }
        self.init(
            roomTaskManager: roomTaskManager,
            scheduledTaskManager: scheduledTaskManager,
            completedTaskManager: completedTaskManager,
            skippedTaskManager: skippedTaskManager,
            completionTransaction: MockCompletionTransactionRepository(
                scheduledRepository: scheduledRepository,
                completedRepository: completedRepository
            ),
            schedulingService: schedulingService,
            calendar: calendar
        )
    }
}
