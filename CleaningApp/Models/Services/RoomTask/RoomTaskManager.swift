import Foundation

@MainActor
final class RoomTaskManager {
	// MARK: - Properties

	private let taskRepository: any RoomTaskRepository
	private let roomRepository: any RoomRepository
	private let roomTaskMapper: RoomTaskMapper
	private let roomMapper = RoomMapper()

	// MARK: - Init

	init(
		taskRepository: any RoomTaskRepository,
		roomRepository: any RoomRepository,
		roomTaskMapper: RoomTaskMapper = RoomTaskMapper()
	) {
		self.taskRepository = taskRepository
		self.roomRepository = roomRepository
		self.roomTaskMapper = roomTaskMapper
	}

	// MARK: - Methods

	func fetchAll() throws -> [RoomTask] {
		let entities = try taskRepository.fetchAll()
		return entities.map(roomTaskMapper.toDomain)
	}

	func fetchAll(for roomId: UUID) throws -> [RoomTask] {
		let entities = try taskRepository.fetchAll(for: roomId)
		return entities.map(roomTaskMapper.toDomain)
	}

	func fetchRoom(for roomId: UUID) throws -> Room? {
		guard let room = try roomRepository.fetch(by: roomId) else { return nil }
		return roomMapper.toDomain(room)
	}

	func save(_ model: RoomTask) throws {
		guard let roomEntity = try roomRepository.fetch(by: model.roomId) else {
			return
		}
		let entity = roomTaskMapper.toEntity(model, roomEntity: roomEntity)
		try taskRepository.save(entity)
	}

	func delete(_ model: RoomTask) throws {
		guard let roomEntity = try roomRepository.fetch(by: model.roomId) else {
			return
		}
		let entity = roomTaskMapper.toEntity(model, roomEntity: roomEntity)
		try taskRepository.delete(entity)
	}

	func update(_ model: RoomTask) throws {
		guard let roomEntity = try roomRepository.fetch(by: model.roomId) else {
			return
		}
		let entity = roomTaskMapper.toEntity(model, roomEntity: roomEntity)
		try taskRepository.update(entity)
	}
}
