import Foundation

// MARK: - TaskScheduleUpdateService

@MainActor
final class TaskScheduleUpdateService {
    private let tasks: RoomTaskManager
    private let scheduled: ScheduledTaskManager
    private let completed: CompletedTaskManager
    private let skipped: SkippedTaskManager
    private let scheduler: SchedulingService
    private let transaction: any TaskPlanTransactionRepository
    private let calendar: Calendar

    init(tasks: RoomTaskManager, scheduled: ScheduledTaskManager, completed: CompletedTaskManager,
         skipped: SkippedTaskManager, scheduler: SchedulingService,
         transaction: any TaskPlanTransactionRepository, calendar: Calendar = .current) {
        self.tasks = tasks
        self.scheduled = scheduled
        self.completed = completed
        self.skipped = skipped
        self.scheduler = scheduler
        self.transaction = transaction
        self.calendar = calendar
    }

    func update(_ task: RoomTask, today: Date, dailyLimit: Int) throws {
        let existingTasks = try tasks.fetchAll()
        guard let previous = existingTasks.first(where: { $0.id == task.id }) else {
            throw CleaningScheduleCoordinatorError.roomTaskNotFound
        }
        let input = SchedulingInput(
            tasks: existingTasks.map { $0.id == task.id ? task : $0 },
            scheduledTasks: try scheduled.fetchAll(), completedTasks: try completed.fetchAll(),
            skippedTasks: try skipped.fetchAll(), today: today, dailyLimit: dailyLimit, calendar: calendar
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
