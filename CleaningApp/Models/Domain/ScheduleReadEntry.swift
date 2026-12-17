import Foundation

// MARK: - ScheduleReadEntry

@MainActor
struct ScheduleReadEntry {
    // MARK: - Properties

    let id: UUID
    let task: RoomTask
    let room: Room
    let date: Date
    let status: ScheduledTaskStatus
    let canUndoReschedule: Bool
    let isBacklog: Bool
    let historyOnlyCompletionID: UUID?
}
