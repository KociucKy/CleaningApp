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
