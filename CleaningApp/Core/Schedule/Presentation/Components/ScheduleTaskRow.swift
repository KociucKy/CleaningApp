import Foundation

// MARK: - ScheduleTaskRow

@MainActor
struct ScheduleTaskRow: Identifiable, Equatable {
    // MARK: - Properties

    let id: UUID
    let name: String
    let roomName: String
    let scheduledDate: Date
    let duration: Int
    let symbolName: String
    let status: ScheduledTaskStatus
    let canUndoReschedule: Bool
    let isBacklog: Bool
    let historyOnlyCompletionID: UUID?

    var accessibilityLabel: String {
        String(localized: .init(
            "schedule.task.accessibility_label", defaultValue: "\(name), \(roomName), \(duration) minutes"
        ))
    }

    var statusDescription: String {
        switch status {
		case .planned: String(localized: .init("schedule.status.planned", defaultValue: "Planned"))
		case .completed: String(localized: .init("schedule.status.completed", defaultValue: "Completed"))
		case .skipped: String(localized: .init("schedule.status.skipped", defaultValue: "Skipped"))
		case .postponed:
            isBacklog
                ? String(localized: .init("schedule.status.postponed", defaultValue: "Backlog"))
                : String(localized: .init("schedule.status.moved", defaultValue: "Postponed"))
		case .cancelled: String(localized: .init("schedule.status.cancelled", defaultValue: "Cancelled"))
        }
    }

    // MARK: - Init

    init(
        id: UUID,
        name: String,
        roomName: String,
        scheduledDate: Date = .now,
        duration: Int,
        symbolName: String,
        status: ScheduledTaskStatus,
        canUndoReschedule: Bool = false,
        isBacklog: Bool = false,
        historyOnlyCompletionID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.roomName = roomName
        self.scheduledDate = scheduledDate
        self.duration = duration
        self.symbolName = symbolName
        self.status = status
        self.canUndoReschedule = canUndoReschedule
        self.isBacklog = isBacklog
        self.historyOnlyCompletionID = historyOnlyCompletionID
    }
}
