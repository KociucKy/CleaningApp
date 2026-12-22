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
    let freshStartDate: Date?

    // MARK: - Init

    init(
        tasks: [RoomTask], scheduledTasks: [ScheduledTask],
        completedTasks: [CompletedTask], skippedTasks: [SkippedTask],
        today: Date, dailyLimit: Int, calendar: Calendar, freshStartDate: Date? = nil
    ) {
        self.tasks = tasks
        self.scheduledTasks = scheduledTasks
        self.completedTasks = completedTasks
        self.skippedTasks = skippedTasks
        self.today = today
        self.dailyLimit = dailyLimit
        self.calendar = calendar
        self.freshStartDate = freshStartDate
    }

    // MARK: - Methods

    func quotaStart(for task: RoomTask) -> Date {
        let created = calendar.startOfDay(for: task.createdAt)
        guard let freshStartDate else { return created }
        return max(created, calendar.startOfDay(for: freshStartDate))
    }

    func replacingOccurrences(with occurrences: [ScheduledTask]) -> Self {
        Self(tasks: tasks, scheduledTasks: occurrences, completedTasks: completedTasks, skippedTasks: skippedTasks,
             today: today, dailyLimit: dailyLimit, calendar: calendar, freshStartDate: freshStartDate)
    }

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
