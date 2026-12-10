import Foundation

@MainActor
final class CompletedTaskManager {
	// MARK: - Properties

	private let repository: any CompletedTaskRepository
	private let mapper: CompletedTaskMapper

	#if MOCK
	var mockRepository: MockCompletedTaskRepository? { repository as? MockCompletedTaskRepository }
	#endif

	// MARK: - Init

	init(
		repository: any CompletedTaskRepository,
		mapper: CompletedTaskMapper = CompletedTaskMapper()
	) {
		self.repository = repository
		self.mapper = mapper
	}

	// MARK: - Methods

	func fetchAll() throws -> [CompletedTask] {
		let entities = try repository.fetchAll()
		return entities.map(mapper.toDomain)
	}

	func fetchSingle(for id: UUID) throws -> CompletedTask? {
		try repository.fetchSingle(for: id).map(mapper.toDomain)
	}

	func fetchAll(for taskId: UUID) throws -> [CompletedTask] {
		let entities = try repository.fetchAllForTaskId(taskId)
		return entities.map(mapper.toDomain)
	}

	func fetchAll(forTaskIDs taskIDs: [UUID]) throws -> [CompletedTask] {
		let entities = try repository.fetchAllForTaskIDs(taskIDs)
		return entities.map(mapper.toDomain)
	}

	func fetchAll(forRoomId roomId: UUID) throws -> [CompletedTask] {
		let entities = try repository.fetchAllForRoomId(roomId)
		return entities.map(mapper.toDomain)
	}

	func fetchAll(forRoomId roomId: UUID, limit: Int, offset: Int) throws -> [CompletedTask] {
		let entities = try repository.fetchAllForRoomId(roomId, limit: limit, offset: offset)
		return entities.map(mapper.toDomain)
	}

	func fetchAll(forRoomId roomId: UUID, legacyTaskIDs: [UUID], limit: Int, offset: Int) throws -> [CompletedTask] {
		try repository.fetchAllForRoomId(roomId, legacyTaskIDs: legacyTaskIDs, limit: limit, offset: offset)
			.map(mapper.toDomain)
	}

	func save(_ item: CompletedTask) throws {
		let entity = mapper.toEntity(item)
		try repository.save(entity)
	}

	func update(_ item: CompletedTask) throws {
		let entity = mapper.toEntity(item)
		try repository.update(entity)
	}

	func delete(_ item: CompletedTask) throws {
		let entity = mapper.toEntity(item)
		try repository.delete(entity)
	}
}
