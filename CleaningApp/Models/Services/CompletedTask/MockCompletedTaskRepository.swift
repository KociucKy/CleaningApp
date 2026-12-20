import Foundation

@MainActor
final class MockCompletedTaskRepository: CompletedTaskRepository {
	// MARK: - Properties

	var items: [CompletedTaskEntity]
	var error: Error?

	// MARK: - Init

	init(
		items: [CompletedTaskEntity] = CompletedTaskEntity.mocks,
		error: Error? = nil
	) {
		self.items = items
		self.error = error
	}

	// MARK: - CompletedTaskRepository

	func fetchAll() throws -> [CompletedTaskEntity] {
		guard error == nil else { throw error! }
		return items
	}

	func fetchAll(from start: Date, until end: Date) throws -> [CompletedTaskEntity] {
		if let error { throw error }
		return items.filter { $0.completedAt >= start && $0.completedAt < end }
	}

	func fetchAll(linkedTo ids: [UUID], outsideStart start: Date, until end: Date) throws -> [CompletedTaskEntity] {
		if let error { throw error }
		let occurrenceIDs = Set(ids)
		return items.filter {
			($0.completedAt < start || $0.completedAt >= end)
				&& $0.scheduledTaskId.map { occurrenceIDs.contains($0) } == true
		}
	}

	func fetchAll(linkedTo occurrenceID: UUID) throws -> [CompletedTaskEntity] {
		if let error { throw error }
		return items.filter { $0.scheduledTaskId == occurrenceID }
	}

	func fetchAllForTaskId(_ id: UUID) throws -> [CompletedTaskEntity] {
		items.filter { $0.taskId == id }
	}

	func fetchLatest(forTaskId id: UUID, before date: Date) throws -> CompletedTaskEntity? {
		if let error { throw error }
		return items.filter { $0.taskId == id && $0.completedAt < date }.max { $0.completedAt < $1.completedAt }
	}

	func countForTaskIDs(_ ids: [UUID], before date: Date) throws -> Int {
		try fetchAllForTaskIDs(ids, before: date).count
	}

	func fetchAllForTaskIDs(_ ids: [UUID], before date: Date) throws -> [CompletedTaskEntity] {
		if let error { throw error }
		let wanted = Set(ids)
		return items.filter { wanted.contains($0.taskId) && $0.completedAt < date }
	}

	func fetchAllForTaskIDs(_ ids: [UUID]) throws -> [CompletedTaskEntity] {
		let taskIDs = Set(ids)
		return items.filter { taskIDs.contains($0.taskId) }
	}

	func fetchAllForRoomId(_ id: UUID) throws -> [CompletedTaskEntity] {
		if let error {
			throw error
		}
		return items.filter { $0.roomId == id }
	}

	func fetchAllForRoomId(_ id: UUID, limit: Int, offset: Int) throws -> [CompletedTaskEntity] {
		if let error {
			throw error
		}

		return items
			.filter { $0.roomId == id }
			.sorted { $0.completedAt > $1.completedAt }
			.dropFirst(offset)
			.prefix(limit)
			.map { $0 }
	}

	func fetchAllForRoomId(_ id: UUID, legacyTaskIDs: [UUID], limit: Int, offset: Int) throws -> [CompletedTaskEntity] {
		if let error { throw error }
		let taskIDs = Set(legacyTaskIDs)
		return Array(items.filter {
			$0.roomId == id || ($0.roomId == nil && $0.scheduledTaskId != nil && taskIDs.contains($0.taskId))
		}.sorted {
			$0.completedAt == $1.completedAt ? $0.id.uuidString < $1.id.uuidString : $0.completedAt > $1.completedAt
		}.dropFirst(offset).prefix(limit))
	}

	func fetchSingle(for id: UUID) throws -> CompletedTaskEntity? {
		items.filter { $0.id == id }.first
	}

	func save(_ item: CompletedTaskEntity) throws {
		if let index = items.firstIndex(where: { $0.id == item.id }) {
			items[index] = item
		} else {
			items.append(item)
		}
	}

	func update(_ item: CompletedTaskEntity) throws {
		guard let index = items.firstIndex(where: { $0.id == item.id }) else {
			return
		}
		items[index] = item
	}

	func delete(_ item: CompletedTaskEntity) throws {
		items.removeAll { $0.id == item.id }
	}
}
