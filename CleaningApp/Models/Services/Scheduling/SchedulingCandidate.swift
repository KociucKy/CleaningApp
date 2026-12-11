import Foundation

// MARK: - SchedulingCandidate

@MainActor
struct SchedulingCandidate: Identifiable, Equatable {
    // MARK: - Properties

    let id: UUID
    let task: RoomTask
    let kind: SchedulingCandidateKind
    let earliestDate: Date
    let latestDate: Date?
    let backlogDate: Date?
    let originalScheduledDate: Date?
    let sourceOccurrenceId: UUID?
    let preferredDate: Date?
    let preferredIntervalDays: Int?
    let intervalAnchorDate: Date?
    let spacingReferenceDates: [Date]

    var effectiveDuration: Int {
        task.learnedDuration ?? task.estimatedDuration.rawValue
    }

    // MARK: - Init

    init(
        id: UUID = UUID(),
        task: RoomTask,
        kind: SchedulingCandidateKind,
        earliestDate: Date,
        latestDate: Date? = nil,
        backlogDate: Date? = nil,
        originalScheduledDate: Date? = nil,
        sourceOccurrenceId: UUID? = nil,
        preferredDate: Date? = nil,
        preferredIntervalDays: Int? = nil,
        intervalAnchorDate: Date? = nil,
        spacingReferenceDates: [Date] = []
    ) {
        self.id = id
        self.task = task
        self.kind = kind
        self.earliestDate = earliestDate
        self.latestDate = latestDate
        self.backlogDate = backlogDate
        self.originalScheduledDate = originalScheduledDate
        self.sourceOccurrenceId = sourceOccurrenceId
        self.preferredDate = preferredDate
        self.preferredIntervalDays = preferredIntervalDays
        self.intervalAnchorDate = intervalAnchorDate
        self.spacingReferenceDates = spacingReferenceDates
    }
}
