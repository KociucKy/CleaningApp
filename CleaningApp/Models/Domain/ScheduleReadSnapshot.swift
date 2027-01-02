import Foundation

// MARK: - ScheduleReadSnapshot

/// A point-in-time Schedule read assembled from persisted records, not a separately stored entity.
@MainActor
struct ScheduleReadSnapshot {
    // MARK: - Properties

    let entries: [ScheduleReadEntry]
    let week: DateInterval
    let hasUpcomingPlannedTasks: Bool
    let hasConfiguredTasks: Bool
    let taskNamesByID: [UUID: String]
    let taskRoomIDsByID: [UUID: UUID]
    let roomNamesByID: [UUID: String]
}
