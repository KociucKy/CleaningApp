import Foundation

// MARK: - CleaningScheduleCoordinatorError

@MainActor
enum CleaningScheduleCoordinatorError: Error, Equatable {
    case scheduledTaskNotFound
    case scheduledTaskIsNotPlanned
    case scheduledTaskIsNotCompleted
    case scheduledTaskIsNotSkipped
    case rescheduleSuccessorNotFound
    case rescheduleDateMatchesOriginalDate
    case rescheduleDateInPast
    case rescheduleDuplicateTask
    case rescheduleDailyLimitExceeded
    case completedTaskHistoryNotFound
    case skippedTaskHistoryNotFound
    case roomTaskNotFound
    case couldNotCalculateSuccessorDate
    case skipSuccessorAlreadyHandled
    case invalidOccurrenceChain
    case roomNotFound
    case duplicateScheduledTask
    case duplicateRoom
    case duplicateRoomTask
    case duplicateCompletionHistory
    case completionDoesNotMatchScheduledTask
    case completionDateInFuture
    case inconsistentSkipHistory
    case pendingPersistenceChanges
    case inconsistentScheduleSettings
}

// MARK: - Rescheduling Messages

extension CleaningScheduleCoordinatorError {
    static func rescheduleMessage(for error: Error) -> String {
        switch error as? Self {
        case .rescheduleDateInPast:
            String(localized: .init("schedule.error.reschedule_past", defaultValue: "Choose today or a future date."))
        case .rescheduleDateMatchesOriginalDate:
            String(localized: .init("schedule.error.reschedule_same_day", defaultValue: "Choose a different date."))
        case .rescheduleDuplicateTask:
            String(localized: .init(
                "schedule.error.reschedule_duplicate",
                defaultValue: "This task is already planned or completed on that day. Choose another date."
            ))
        case .rescheduleDailyLimitExceeded:
            String(localized: .init(
                "schedule.error.reschedule_capacity",
                defaultValue: "This task does not fit within that day’s time limit. Choose another date."
            ))
        default:
            String(localized: .init(
                "schedule.error.reschedule_failed",
                defaultValue: "The task could not be rescheduled. Please try again."
            ))
        }
    }
}
