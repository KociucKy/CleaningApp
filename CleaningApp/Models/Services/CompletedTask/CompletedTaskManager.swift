import Foundation

@MainActor
final class CompletedTaskManager {
	// MARK: - Properties

	private static let maxIDsPerQuery = 200
	private static let minimumTasksForBatchIntervalLookup = 32
	private static let maxAverageHistoryForBatchLookup = 64

	private let repository: any CompletedTaskRepository
	private let mapper: CompletedTaskMapper
	private let activityHistory: GamificationHistoryStore?

	// MARK: - Init

	init(
		repository: any CompletedTaskRepository,
		mapper: CompletedTaskMapper = CompletedTaskMapper(),
		activityHistory: GamificationHistoryStore? = nil
	) {
		self.repository = repository
		self.mapper = mapper
		self.activityHistory = activityHistory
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

	/// Loads the completion history needed to plan the given week and task frequencies.
	func fetchForPlanning(
		monthlyTaskIDs: [UUID],
		intervalTaskIDs: [UUID],
		from start: Date,
		until end: Date,
		plannedOccurrenceIDs: [UUID],
		excludingIDs: Set<UUID> = []
	) throws -> [CompletedTask] {
		var entities = try repository.fetchAll(from: start, until: end)
		try appendMonthlyHistory(for: monthlyTaskIDs, to: &entities)
		try appendIntervalAnchors(for: intervalTaskIDs, before: start, excludingIDs: excludingIDs, to: &entities)
		try appendLinkedHistory(for: plannedOccurrenceIDs, outsideStart: start, until: end, to: &entities)
		return preparePlanningResults(entities, excludingIDs: excludingIDs)
	}

	func fetchForSchedule(from start: Date, until end: Date, occurrenceIDs: [UUID]) throws -> [CompletedTask] {
		var entities = try repository.fetchAll(from: start, until: end)
		let relevantIDs = occurrenceIDs + entities.compactMap(\.scheduledTaskId)
		try appendLinkedHistory(for: relevantIDs, outsideStart: start, until: end, to: &entities)
		return entities.sorted { $0.completedAt < $1.completedAt }.map(mapper.toDomain)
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
		activityHistory?.invalidate()
	}

	func update(_ item: CompletedTask) throws {
		let entity = mapper.toEntity(item)
		try repository.update(entity)
		activityHistory?.invalidate()
	}

	func delete(_ item: CompletedTask) throws {
		let entity = mapper.toEntity(item)
		try repository.delete(entity)
		activityHistory?.invalidate()
	}

	// MARK: - Private

	private func appendMonthlyHistory(for taskIDs: [UUID], to entities: inout [CompletedTaskEntity]) throws {
		try forEachUniqueIDBatch(taskIDs) { batch in
			entities += try repository.fetchAllForTaskIDs(batch)
		}
	}

	private func appendIntervalAnchors(for taskIDs: [UUID], before date: Date, excludingIDs: Set<UUID>,
	                                   to entities: inout [CompletedTaskEntity]) throws {
		try forEachUniqueIDBatch(taskIDs) { batch in
			if batch.count < Self.minimumTasksForBatchIntervalLookup {
				for id in batch {
					if let latest = try latestIntervalCompletion(for: id, before: date, excludingIDs: excludingIDs) {
						entities.append(latest)
					}
				}
			} else {
				entities += try latestIntervalCompletions(for: batch, before: date, excludingIDs: excludingIDs)
			}
		}
	}

	private func appendLinkedHistory(for occurrenceIDs: [UUID], outsideStart start: Date, until end: Date,
	                                 to entities: inout [CompletedTaskEntity]) throws {
		try forEachUniqueIDBatch(occurrenceIDs) { batch in
			entities += try repository.fetchAll(linkedTo: batch, outsideStart: start, until: end)
		}
	}

	private func preparePlanningResults(_ entities: [CompletedTaskEntity], excludingIDs: Set<UUID>) -> [CompletedTask] {
		Dictionary(grouping: entities.filter { !excludingIDs.contains($0.id) }, by: \.persistentModelID)
			.values.compactMap(\.first)
			.sorted { $0.completedAt < $1.completedAt }.map(mapper.toDomain)
	}

	private func forEachUniqueIDBatch(_ ids: [UUID], perform: ([UUID]) throws -> Void) rethrows {
		let uniqueIDs = Array(Set(ids))
		for offset in stride(from: 0, to: uniqueIDs.count, by: Self.maxIDsPerQuery) {
			let end = min(offset + Self.maxIDsPerQuery, uniqueIDs.count)
			try perform(Array(uniqueIDs[offset ..< end]))
		}
	}

	private func latestIntervalCompletions(for ids: [UUID], before date: Date, excludingIDs: Set<UUID>) throws
		-> [CompletedTaskEntity] {
		let count = try repository.countForTaskIDs(ids, before: date)
		guard count > 0 else { return [] }
		// Sparse history favors one batched read; dense history avoids materializing every old record.
		if count / ids.count <= Self.maxAverageHistoryForBatchLookup {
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
}
