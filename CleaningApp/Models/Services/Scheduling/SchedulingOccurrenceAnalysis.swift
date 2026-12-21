import Foundation

// MARK: - SchedulingOccurrenceAnalysis

@MainActor
struct SchedulingOccurrenceAnalysis: Equatable {
    // MARK: - Properties

    let preservedOccurrences: [ScheduledTask]
    let overdueOccurrences: [ScheduledTask]
    let backlogOccurrences: [ScheduledTask]
    let invalidTaskIDs: Set<UUID>

    // MARK: - Init

    init(
        preservedOccurrences: [ScheduledTask],
        overdueOccurrences: [ScheduledTask],
        backlogOccurrences: [ScheduledTask],
        invalidTaskIDs: Set<UUID> = []
    ) {
        self.preservedOccurrences = preservedOccurrences
        self.overdueOccurrences = overdueOccurrences
        self.backlogOccurrences = backlogOccurrences
        self.invalidTaskIDs = invalidTaskIDs
    }
}
