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
         transaction: RoomPlanTransactionManager, calendar: Calendar = .current) {
        self.rooms = rooms
        self.tasks = tasks
        self.scheduled = scheduled
        self.skipped = skipped
        self.scheduler = scheduler
        completionLoader = SchedulingCompletionLoader(completed: completed, scheduler: scheduler)
        self.transaction = transaction
        self.calendar = calendar
    }

    func apply(_ change: RoomStructureChange, today: Date, dailyLimit: Int) throws {
        let currentRooms = try rooms.fetchAll()
        var currentTasks = try tasks.fetchAll()
        var deletedTaskIDs = Set<UUID>()
        switch change {
        case let .saveRoom(room):
            guard !currentRooms.contains(where: { $0.id == room.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateRoom
            }
        case let .updateRoom(room):
            guard currentRooms.contains(where: { $0.id == room.id }) else {
                throw CleaningScheduleCoordinatorError.roomNotFound
            }
        case let .deleteRoom(roomID):
            deletedTaskIDs = Set(currentTasks.filter { $0.roomId == roomID }.map(\.id))
            currentTasks.removeAll { deletedTaskIDs.contains($0.id) }
        case let .saveTask(task):
            guard currentRooms.contains(where: { $0.id == task.roomId }) else {
                throw CleaningScheduleCoordinatorError.roomNotFound
            }
            guard !currentTasks.contains(where: { $0.id == task.id }) else {
                throw CleaningScheduleCoordinatorError.duplicateRoomTask
            }
            currentTasks.append(task)
        case let .deleteTask(taskID):
            deletedTaskIDs.insert(taskID)
            currentTasks.removeAll { $0.id == taskID }
        }
        let occurrences = try scheduled.fetchAll().filter { !deletedTaskIDs.contains($0.taskId) }
        let input = SchedulingInput(
            tasks: currentTasks,
            scheduledTasks: occurrences,
            completedTasks: try completionLoader.load(tasks: currentTasks, occurrences: occurrences,
                                                       today: today, calendar: calendar),
            skippedTasks: try skipped.fetchAll(),
            today: today, dailyLimit: dailyLimit, calendar: calendar
        )
        let mutation = scheduler.makeMutation(input: input)
        try transaction.apply(change: change, deletingOccurrencesFor: deletedTaskIDs, schedule: mutation)
    }
}
