import Foundation

// MARK: - CompletionHistoryReadService

@MainActor
final class CompletionHistoryReadService {
    private let roomTaskManager: RoomTaskManager
    private let completedTaskManager: CompletedTaskManager

    init(roomTaskManager: RoomTaskManager, completedTaskManager: CompletedTaskManager) {
        self.roomTaskManager = roomTaskManager
        self.completedTaskManager = completedTaskManager
    }

    func fetch(forRoomID roomID: UUID, limit: Int, offset: Int) throws -> [CompletedTask] {
        let tasks = try roomTaskManager.fetchAll(for: roomID)
        let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        return try completedTaskManager.fetchAll(
            forRoomId: roomID,
            legacyTaskIDs: tasks.map(\.id),
            limit: limit,
            offset: offset
        ).map { completion in
            CompletedTask(
                id: completion.id,
                taskId: completion.taskId,
                roomId: completion.roomId,
                roomName: completion.roomName,
                taskName: completion.taskName,
                currentTaskName: completion.taskName == nil ? tasksByID[completion.taskId]?.name : nil,
                scheduledTaskId: completion.scheduledTaskId,
                completedAt: completion.completedAt,
                measuredDuration: completion.measuredDuration
            )
        }
    }
}
