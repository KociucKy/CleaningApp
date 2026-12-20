import Foundation
import SwiftData

@MainActor
protocol CompletedTaskRepository {
	func fetchAll() throws -> [CompletedTaskEntity]
	func fetchAll(from start: Date, until end: Date) throws -> [CompletedTaskEntity]
	func fetchAll(linkedTo ids: [UUID], outsideStart start: Date, until end: Date) throws -> [CompletedTaskEntity]
	func fetchAll(linkedTo occurrenceID: UUID) throws -> [CompletedTaskEntity]
	func fetchAllForTaskId(_ id: UUID) throws -> [CompletedTaskEntity]
	func fetchLatest(forTaskId id: UUID, before date: Date) throws -> CompletedTaskEntity?
	func countForTaskIDs(_ ids: [UUID], before date: Date) throws -> Int
	func fetchAllForTaskIDs(_ ids: [UUID], before date: Date) throws -> [CompletedTaskEntity]
	func fetchAllForTaskIDs(_ ids: [UUID]) throws -> [CompletedTaskEntity]
	func fetchAllForRoomId(_ id: UUID) throws -> [CompletedTaskEntity]
	func fetchAllForRoomId(_ id: UUID, limit: Int, offset: Int) throws -> [CompletedTaskEntity]
	func fetchAllForRoomId(_ id: UUID, legacyTaskIDs: [UUID], limit: Int, offset: Int) throws -> [CompletedTaskEntity]
	func fetchSingle(for id: UUID) throws -> CompletedTaskEntity?
	func save(_ item: CompletedTaskEntity) throws
	func update(_ item: CompletedTaskEntity) throws
	func delete(_ item: CompletedTaskEntity) throws
}

extension CompletedTaskRepository {
	func fetchAll(linkedTo occurrenceID: UUID) throws -> [CompletedTaskEntity] {
		try fetchAll().filter { $0.scheduledTaskId == occurrenceID }
	}

	func fetchLatest(forTaskId id: UUID, before date: Date) throws -> CompletedTaskEntity? {
		try fetchAllForTaskId(id).filter { $0.completedAt < date }.max { $0.completedAt < $1.completedAt }
	}

	func countForTaskIDs(_ ids: [UUID], before date: Date) throws -> Int {
		try fetchAllForTaskIDs(ids).filter { $0.completedAt < date }.count
	}

	func fetchAllForTaskIDs(_ ids: [UUID], before date: Date) throws -> [CompletedTaskEntity] {
		try fetchAllForTaskIDs(ids).filter { $0.completedAt < date }
	}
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
