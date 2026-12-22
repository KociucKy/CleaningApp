import Foundation

// MARK: - RoomStructureChange

@MainActor
enum RoomStructureChange {
    case saveRoom(Room)
    case updateRoom(Room)
    case deleteRoom(UUID)
    case saveTask(RoomTask)
    case deleteTask(UUID)
}
