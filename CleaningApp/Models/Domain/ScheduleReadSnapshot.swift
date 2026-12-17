import Foundation

// MARK: - ScheduleReadSnapshot

@MainActor
struct ScheduleReadSnapshot {
    // MARK: - Properties

    let entries: [ScheduleReadEntry]
    let hasUpcomingPlannedTasks: Bool
}
