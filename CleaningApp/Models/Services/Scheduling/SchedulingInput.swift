import Foundation

// MARK: - SchedulingInput

@MainActor
struct SchedulingInput {
    // MARK: - Properties

    let tasks: [RoomTask]
    let scheduledTasks: [ScheduledTask]
    let completedTasks: [CompletedTask]
    let skippedTasks: [SkippedTask]
    let today: Date
    let dailyLimit: Int
    let calendar: Calendar

    // MARK: - Methods

    func deferredSources(after endDate: Date) -> [ScheduledTask] {
        let byID = Dictionary(scheduledTasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return scheduledTasks.compactMap { occurrence in
            guard occurrence.status == .planned,
                  calendar.startOfDay(for: occurrence.scheduledDate) > endDate,
                  let sourceID = occurrence.sourceOccurrenceId,
                  let source = byID[sourceID], source.taskId == occurrence.taskId,
                  source.status == .postponed || source.status == .skipped else { return nil }
            return source
        }
    }
}
