import Foundation
import SwiftData

/// Provides completion-history access. Fetch results have no guaranteed order unless documented.
@MainActor
protocol CompletedTaskRepository {
	/// Fetches all completions.
	func fetchAll() throws -> [CompletedTaskEntity]

	/// Fetches completions in `[start, end)`: `start` is included and `end` is excluded.
	func fetchAll(from start: Date, until end: Date) throws -> [CompletedTaskEntity]

	/// Fetches completions linked to any supplied occurrence, where the completion date is outside `[start, end)`.
	/// The occurrence IDs refer to scheduled occurrences, not room tasks.
	func fetchAll(linkedTo ids: [UUID], outsideStart start: Date, until end: Date) throws -> [CompletedTaskEntity]

	/// Fetches every completion linked to the supplied scheduled occurrence, regardless of completion date.
	func fetchAll(linkedTo occurrenceID: UUID) throws -> [CompletedTaskEntity]

	/// Fetches every completion for a single room task, regardless of completion date or room.
	func fetchAllForTaskId(_ id: UUID) throws -> [CompletedTaskEntity]

	/// Fetches the most recent completion for a room task strictly before `date`, or `nil` if there is none.
	/// When dates tie, which matching completion is returned is unspecified.
	func fetchLatest(forTaskId id: UUID, before date: Date) throws -> CompletedTaskEntity?

	/// Counts completion records for the supplied room tasks strictly before `date`.
	/// Multiple completions for one task are counted separately.
	func countForTaskIDs(_ ids: [UUID], before date: Date) throws -> Int

	/// Fetches completions for the supplied room tasks strictly before `date`.
	func fetchAllForTaskIDs(_ ids: [UUID], before date: Date) throws -> [CompletedTaskEntity]

	/// Fetches completions for the supplied room tasks without a date restriction.
	func fetchAllForTaskIDs(_ ids: [UUID]) throws -> [CompletedTaskEntity]

	/// Fetches completions whose saved room ID matches `id`.
	func fetchAllForRoomId(_ id: UUID) throws -> [CompletedTaskEntity]

	/// Fetches a page of completions whose saved room ID matches `id`, ordered by completion date, newest first.
	/// Use a positive `limit` and a nonnegative `offset`, measured in completion records.
	func fetchAllForRoomId(_ id: UUID, limit: Int, offset: Int) throws -> [CompletedTaskEntity]

	/// Fetches a page for a room, including legacy completions with no saved room ID when they have a
	/// scheduled-occurrence link and their task ID is in `legacyTaskIDs`.
	/// Results are ordered by completion date, newest first, then by completion ID. Use a positive `limit`
	/// and a nonnegative `offset`, measured in completion records.
	func fetchAllForRoomId(_ id: UUID, legacyTaskIDs: [UUID], limit: Int, offset: Int) throws -> [CompletedTaskEntity]

	/// Fetches a completion by its completion ID, or `nil` if none exists.
	func fetchSingle(for id: UUID) throws -> CompletedTaskEntity?
	func save(_ item: CompletedTaskEntity) throws
	func update(_ item: CompletedTaskEntity) throws
	func delete(_ item: CompletedTaskEntity) throws
}

@MainActor
final class SwiftDataCompletedTaskRepository: CompletedTaskRepository {
	// MARK: - Properties

	private let container: ModelContainer
	private var mainContext: ModelContext {
		container.mainContext
	}

	// MARK: - Init

	init(container: ModelContainer) {
		self.container = container
	}

	// MARK: - Methods

	func fetchAll() throws -> [CompletedTaskEntity] {
		let descriptor = FetchDescriptor<CompletedTaskEntity>(sortBy: [SortDescriptor(\.completedAt)])
		return try mainContext.fetch(descriptor)
	}

	func fetchAll(from start: Date, until end: Date) throws -> [CompletedTaskEntity] {
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.completedAt >= start && $0.completedAt < end },
			sortBy: [SortDescriptor(\.completedAt)]
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchAll(linkedTo ids: [UUID], outsideStart start: Date, until end: Date) throws -> [CompletedTaskEntity] {
		guard !ids.isEmpty else { return [] }
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { completion in
				if let occurrenceID = completion.scheduledTaskId {
					return (completion.completedAt < start || completion.completedAt >= end) && ids.contains(occurrenceID)
				} else {
					return false
				}
			},
			sortBy: [SortDescriptor(\.completedAt)]
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchAll(linkedTo occurrenceID: UUID) throws -> [CompletedTaskEntity] {
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.scheduledTaskId == occurrenceID },
			sortBy: [SortDescriptor(\.completedAt)]
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchAllForTaskId(_ id: UUID) throws -> [CompletedTaskEntity] {
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.taskId == id },
			sortBy: [SortDescriptor(
				\.completedAt
			)]
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchLatest(forTaskId id: UUID, before date: Date) throws -> CompletedTaskEntity? {
		var descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.taskId == id && $0.completedAt < date },
			sortBy: [SortDescriptor(\.completedAt, order: .reverse)]
		)
		descriptor.fetchLimit = 1
		return try mainContext.fetch(descriptor).first
	}

	func countForTaskIDs(_ ids: [UUID], before date: Date) throws -> Int {
		guard !ids.isEmpty else { return 0 }
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { ids.contains($0.taskId) && $0.completedAt < date }
		)
		return try mainContext.fetchCount(descriptor)
	}

	func fetchAllForTaskIDs(_ ids: [UUID], before date: Date) throws -> [CompletedTaskEntity] {
		guard !ids.isEmpty else { return [] }
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { ids.contains($0.taskId) && $0.completedAt < date }
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchAllForTaskIDs(_ ids: [UUID]) throws -> [CompletedTaskEntity] {
		guard !ids.isEmpty else {
			return []
		}

		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { ids.contains($0.taskId) },
			sortBy: [SortDescriptor(\.completedAt)]
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchAllForRoomId(_ id: UUID) throws -> [CompletedTaskEntity] {
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.roomId == id },
			sortBy: [SortDescriptor(\.completedAt)]
		)
		return try mainContext.fetch(descriptor)
	}

	func fetchAllForRoomId(_ id: UUID, limit: Int, offset: Int) throws -> [CompletedTaskEntity] {
		var descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.roomId == id },
			sortBy: [SortDescriptor(\.completedAt, order: .reverse)]
		)
		descriptor.fetchLimit = limit
		descriptor.fetchOffset = offset
		return try mainContext.fetch(descriptor)
	}

	func fetchAllForRoomId(_ id: UUID, legacyTaskIDs: [UUID], limit: Int, offset: Int) throws -> [CompletedTaskEntity] {
		var descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate {
				$0.roomId == id || ($0.roomId == nil && $0.scheduledTaskId != nil && legacyTaskIDs.contains($0.taskId))
			},
			sortBy: [SortDescriptor(\.completedAt, order: .reverse), SortDescriptor(\.id)]
		)
		descriptor.fetchLimit = limit
		descriptor.fetchOffset = offset
		return try mainContext.fetch(descriptor)
	}

	func fetchSingle(for id: UUID) throws -> CompletedTaskEntity? {
		let descriptor = FetchDescriptor<CompletedTaskEntity>(
			predicate: #Predicate { $0.id == id },
			sortBy: [SortDescriptor(\.completedAt)]
		)
		return try mainContext.fetch(descriptor).first
	}

	func save(_ entity: CompletedTaskEntity) throws {
		mainContext.insert(entity)
		try mainContext.save()
	}

	func update(_ item: CompletedTaskEntity) throws {
		guard let existingEntity = try fetchSingle(for: item.id) else {
			return
		}

		existingEntity.taskId = item.taskId
		existingEntity.roomId = item.roomId
		existingEntity.roomName = item.roomName
		existingEntity.taskName = item.taskName
		existingEntity.scheduledTaskId = item.scheduledTaskId
		existingEntity.completedAt = item.completedAt
		existingEntity.measuredDuration = item.measuredDuration

		try mainContext.save()
	}

	func delete(_ entity: CompletedTaskEntity) throws {
		guard let existingEntity = try fetchSingle(for: entity.id) else {
			return
		}
		mainContext.delete(existingEntity)
		try mainContext.save()
	}
}
