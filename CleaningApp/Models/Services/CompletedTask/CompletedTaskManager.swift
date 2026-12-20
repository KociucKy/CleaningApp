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

	func fetchAll(from start: Date, until end: Date) throws -> [CompletedTask] {
		try repository.fetchAll(from: start, until: end).map(mapper.toDomain)
	}

	func fetchAll(linkedTo occurrenceID: UUID) throws -> [CompletedTask] {
		try repository.fetchAll(linkedTo: occurrenceID).map(mapper.toDomain)
	}

	func fetchForPlanning(monthlyTaskIDs: [UUID], intervalTaskIDs: [UUID],
	                      from start: Date, until end: Date, plannedOccurrenceIDs: [UUID],
	                      excludingIDs: Set<UUID> = []) throws -> [CompletedTask] {
		var entities = try repository.fetchAll(from: start, until: end)
		let monthlyIDs = Array(Set(monthlyTaskIDs))
		for offset in stride(from: 0, to: monthlyIDs.count, by: 200) {
			let batch = Array(monthlyIDs[offset ..< min(offset + 200, monthlyIDs.count)])
			entities += try repository.fetchAllForTaskIDs(batch)
		}
		let intervalIDs = Array(Set(intervalTaskIDs))
		for offset in stride(from: 0, to: intervalIDs.count, by: 200) {
			let batch = Array(intervalIDs[offset ..< min(offset + 200, intervalIDs.count)])
			if batch.count < 32 {
				for id in batch {
					if let latest = try latestIntervalCompletion(for: id, before: start, excludingIDs: excludingIDs) {
						entities.append(latest)
					}
				}
			} else {
				entities += try latestIntervalCompletions(for: batch, before: start, excludingIDs: excludingIDs)
			}
		}
		let plannedIDs = Array(Set(plannedOccurrenceIDs))
		for offset in stride(from: 0, to: plannedIDs.count, by: 200) {
			let batch = Array(plannedIDs[offset ..< min(offset + 200, plannedIDs.count)])
			entities += try repository.fetchAll(linkedTo: batch, outsideStart: start, until: end)
		}
		return Dictionary(grouping: entities.filter { !excludingIDs.contains($0.id) }, by: \.persistentModelID)
			.values.compactMap(\.first)
			.sorted { $0.completedAt < $1.completedAt }.map(mapper.toDomain)
	}

	private func latestIntervalCompletions(for ids: [UUID], before date: Date, excludingIDs: Set<UUID>) throws
		-> [CompletedTaskEntity] {
		let count = try repository.countForTaskIDs(ids, before: date)
		guard count > 0 else { return [] }
		// Sparse history favors one batched read; dense history avoids materializing every old record.
		if count / ids.count <= 64 {
			let older = try repository.fetchAllForTaskIDs(ids, before: date)
			let eligible = older.filter { !excludingIDs.contains($0.id) }
			let latest = eligible.reduce(into: [UUID: CompletedTaskEntity]()) { result, item in
				if let existing = result[item.taskId], existing.completedAt >= item.completedAt { return }
				result[item.taskId] = item
			}
			return Array(latest.values)
		}
		return try ids.compactMap { try latestIntervalCompletion(for: $0, before: date, excludingIDs: excludingIDs) }
	}

	private func latestIntervalCompletion(for taskID: UUID, before date: Date, excludingIDs: Set<UUID>) throws
		-> CompletedTaskEntity? {
		guard let latest = try repository.fetchLatest(forTaskId: taskID, before: date) else { return nil }
		guard excludingIDs.contains(latest.id) else { return latest }
		return try repository.fetchAllForTaskId(taskID).filter {
			$0.completedAt < date && !excludingIDs.contains($0.id)
		}.max { $0.completedAt < $1.completedAt }
	}

	func fetchForSchedule(from start: Date, until end: Date, occurrenceIDs: [UUID]) throws -> [CompletedTask] {
		let inWeek = try repository.fetchAll(from: start, until: end)
		let relevantIDs = Array(Set(occurrenceIDs + inWeek.compactMap(\.scheduledTaskId)))
		var outsideWeek: [CompletedTaskEntity] = []
		for offset in stride(from: 0, to: relevantIDs.count, by: 200) {
			let batch = Array(relevantIDs[offset ..< min(offset + 200, relevantIDs.count)])
			outsideWeek += try repository.fetchAll(linkedTo: batch, outsideStart: start, until: end)
		}
		return (inWeek + outsideWeek).sorted { $0.completedAt < $1.completedAt }.map(mapper.toDomain)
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
