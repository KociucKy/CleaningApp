import Foundation

// MARK: - TaskScheduleUpdateCoordinator

@MainActor
final class TaskScheduleUpdateCoordinator {
    private let tasks: RoomTaskManager
    private let scheduled: ScheduledTaskManager
    private let skipped: SkippedTaskManager
    private let scheduler: SchedulingService
    private let completionLoader: SchedulingCompletionLoader
    private let transaction: TaskPlanTransactionManager
    private let calendar: Calendar

    init(tasks: RoomTaskManager, scheduled: ScheduledTaskManager, completed: CompletedTaskManager,
         skipped: SkippedTaskManager, scheduler: SchedulingService,
         transaction: TaskPlanTransactionManager,
         recurrenceCalculator: any SchedulingRecurrenceRuleProviding = SchedulingRecurrenceCalculator(),
         calendar: Calendar = .current) {
        self.tasks = tasks
        self.scheduled = scheduled
        self.skipped = skipped
        self.scheduler = scheduler
        completionLoader = SchedulingCompletionLoader(completed: completed, scheduler: scheduler,
                                                      recurrenceCalculator: recurrenceCalculator)
        self.transaction = transaction
        self.calendar = calendar
    }

    func update(_ task: RoomTask, today: Date, dailyLimit: Int) throws {
        let existingTasks = try tasks.fetchAll()
        guard let previous = existingTasks.first(where: { $0.id == task.id }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        let revisedTasks = existingTasks.map { $0.id == task.id ? task : $0 }
        let occurrences = try scheduled.fetchAll()
        let input = SchedulingInput(
            tasks: revisedTasks,
            scheduledTasks: occurrences,
            completedTasks: try completionLoader.load(tasks: revisedTasks, occurrences: occurrences,
                                                       today: today, calendar: calendar),
            skippedTasks: try skipped.fetchAll(), today: today, dailyLimit: dailyLimit, calendar: calendar,
            freshStartDate: try scheduler.fetchFreshStartDate()
        )
        let previousDuration = previous.learnedDuration ?? previous.estimatedDuration.rawValue
        let updatedDuration = task.learnedDuration ?? task.estimatedDuration.rawValue
        let affectsSchedule = previous.frequency.canonicalized != task.frequency.canonicalized
            || previousDuration != updatedDuration
        let mutation = affectsSchedule
            ? scheduler.makeReplanMutation(input: input, taskIDs: [task.id])
            : scheduler.makeMutation(input: input)
        try transaction.apply(task: task, schedule: mutation)
    }
}
