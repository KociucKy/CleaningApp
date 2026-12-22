import Foundation

// MARK: - RoomStructureScheduleCoordinator

@MainActor
final class RoomStructureScheduleCoordinator {
    private let rooms: RoomManager
    private let tasks: RoomTaskManager
    private let scheduled: ScheduledTaskManager
    private let skipped: SkippedTaskManager
    private let scheduler: SchedulingService
    private let completionLoader: SchedulingCompletionLoader
    private let transaction: RoomPlanTransactionManager
    private let calendar: Calendar

    init(rooms: RoomManager, tasks: RoomTaskManager, scheduled: ScheduledTaskManager,
         completed: CompletedTaskManager, skipped: SkippedTaskManager, scheduler: SchedulingService,
         transaction: RoomPlanTransactionManager,
         recurrenceCalculator: any SchedulingRecurrenceRuleProviding = SchedulingRecurrenceCalculator(),
         calendar: Calendar = .current) {
        self.rooms = rooms
        self.tasks = tasks
        self.scheduled = scheduled
        self.skipped = skipped
        self.scheduler = scheduler
        completionLoader = SchedulingCompletionLoader(completed: completed, scheduler: scheduler,
                                                      recurrenceCalculator: recurrenceCalculator)
        self.transaction = transaction
        self.calendar = calendar
    }

    func apply(_ change: RoomStructureChange, today: Date, dailyLimit: Int) throws {
        let currentRooms = try rooms.fetchAll()
        var currentTasks = try tasks.fetchAll()
        let deletedTaskIDs = try prepareChange(change, rooms: currentRooms, tasks: &currentTasks)
        let mutation = try makeScheduleMutation(tasks: currentTasks, deletingTaskIDs: deletedTaskIDs,
                                                today: today, dailyLimit: dailyLimit)
        try transaction.apply(change: change, deletingOccurrencesFor: deletedTaskIDs, schedule: mutation)
    }

    // MARK: - Private

    private func prepareChange(_ change: RoomStructureChange, rooms: [Room], tasks: inout [RoomTask]) throws
        -> Set<UUID> {
        var deletedTaskIDs = Set<UUID>()
        switch change {
        case let .saveRoom(room):
            guard !rooms.contains(where: { $0.id == room.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateRoom
            }
        case let .updateRoom(room):
            guard rooms.contains(where: { $0.id == room.id }) else {
                throw CleaningScheduleCoordinatorError.roomNotFound
            }
        case let .deleteRoom(roomID):
            deletedTaskIDs = Set(tasks.filter { $0.roomId == roomID }.map(\.id))
            tasks.removeAll { deletedTaskIDs.contains($0.id) }
        case let .saveTask(task):
            guard rooms.contains(where: { $0.id == task.roomId }) else {
                throw CleaningScheduleCoordinatorError.roomNotFound
            }
            guard !tasks.contains(where: { $0.id == task.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateRoomTask
            }
            tasks.append(task)
        case let .deleteTask(taskID):
            deletedTaskIDs.insert(taskID)
            tasks.removeAll { $0.id == taskID }
        }
        return deletedTaskIDs
    }

    private func makeScheduleMutation(tasks: [RoomTask], deletingTaskIDs deletedTaskIDs: Set<UUID>,
                                      today: Date, dailyLimit: Int) throws -> ScheduleMutation {
        let occurrences = try scheduled.fetchAll().filter { !deletedTaskIDs.contains($0.taskId) }
        let input = SchedulingInput(
            tasks: tasks,
            scheduledTasks: occurrences,
            completedTasks: try completionLoader.load(tasks: tasks, occurrences: occurrences,
                                                       today: today, calendar: calendar),
            skippedTasks: try skipped.fetchAll(),
            today: today, dailyLimit: dailyLimit, calendar: calendar,
            freshStartDate: try scheduler.fetchFreshStartDate()
        )
        return scheduler.makeMutation(input: input)
    }
}
