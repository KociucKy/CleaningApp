import Foundation

// MARK: - ScheduleReadEntry

/// A derived Schedule item assembled from existing task, room, occurrence, and completion data.
/// It is a read model and is not stored as a separate entity.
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
