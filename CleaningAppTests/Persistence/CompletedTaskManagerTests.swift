import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - CompletedTaskManagerTests

@Suite(.tags(.persistence, .rooms))
@MainActor
struct CompletedTaskManagerTests {
	@Test(arguments: [false, true])
	func scheduleFetchIncludesWeekAndRelatedOutsideCompletions(useSwiftData: Bool) throws {
		let repository: any CompletedTaskRepository
		if useSwiftData {
			let container = try ModelContainer(for: CompletedTaskEntity.self,
			                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
			repository = SwiftDataCompletedTaskRepository(container: container)
		} else {
			repository = MockCompletedTaskRepository(items: [])
		}
		let manager = CompletedTaskManager(repository: repository)
		let start = Date(timeIntervalSince1970: 1_800_000_000)
		let end = start.addingTimeInterval(7 * 24 * 60 * 60)
		let scheduledHere = UUID()
		let completedHere = UUID()
		let movedOut = CompletedTask(taskId: UUID(), scheduledTaskId: scheduledHere,
		                             completedAt: start.addingTimeInterval(-1))
		let movedIn = CompletedTask(taskId: UUID(), scheduledTaskId: completedHere, completedAt: start)
		let earlierDuplicate = CompletedTask(taskId: movedIn.taskId, scheduledTaskId: completedHere,
		                                    completedAt: start.addingTimeInterval(-100))
		let historyOnly = CompletedTask(taskId: UUID(), completedAt: end.addingTimeInterval(-1))
		let outside = CompletedTask(taskId: UUID(), scheduledTaskId: UUID(), completedAt: end)
		for completion in [movedOut, movedIn, earlierDuplicate, historyOnly, outside] {
			try manager.save(completion)
		}

		let result = try manager.fetchForSchedule(from: start, until: end, occurrenceIDs: [scheduledHere])

		#expect(Set(result.map(\.id)) == [movedOut.id, movedIn.id, earlierDuplicate.id, historyOnly.id])
		#expect(result.map(\.completedAt) == result.map(\.completedAt).sorted())
	}

	@Test(arguments: [false, true])
	func scheduleFetchHandlesMoreThanOneBatchOfLinkedOccurrences(useSwiftData: Bool) throws {
		let repository: any CompletedTaskRepository
		if useSwiftData {
			let container = try ModelContainer(for: CompletedTaskEntity.self,
			                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
			repository = SwiftDataCompletedTaskRepository(container: container)
		} else {
			repository = MockCompletedTaskRepository(items: [])
		}
		let manager = CompletedTaskManager(repository: repository)
		let start = Date(timeIntervalSince1970: 1_800_000_000)
		let end = start.addingTimeInterval(7 * 24 * 60 * 60)
		let occurrences = (0 ..< 205).map { _ in UUID() }
		for occurrenceID in occurrences {
			try manager.save(CompletedTask(taskId: UUID(), scheduledTaskId: occurrenceID,
			                               completedAt: start.addingTimeInterval(-1)))
		}

		let result = try manager.fetchForSchedule(from: start, until: end, occurrenceIDs: occurrences)

		#expect(Set(result.compactMap(\.scheduledTaskId)) == Set(occurrences))
		#expect(result.count == occurrences.count)
	}

	// MARK: - fetchAll

	@Test func fetchAll_returnsMappedDomainModels() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		let tasks = try manager.fetchAll()
		#expect(tasks.count == CompletedTaskEntity.mocks.count)
	}

	@Test func fetchAll_returnsEmptyWhenRepositoryIsEmpty() throws {
		let repo = MockCompletedTaskRepository()
		repo.items = []
		let manager = CompletedTaskManager(repository: repo)
		#expect(try manager.fetchAll().isEmpty)
	}

	@Test func fetchAll_mapsIdAndTaskIdCorrectly() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		let tasks = try manager.fetchAll()
		let ids = tasks.map(\.id)
		let entityIds = CompletedTaskEntity.mocks.map(\.id)
		#expect(Set(ids) == Set(entityIds))
	}

	// MARK: - fetchAll(for:)

	@Test func fetchAllForTask_returnsMatchingDomainModels() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		let tasks = try manager.fetchAll(for: RoomTask.mockId)
		#expect(tasks.count == 2)
		#expect(tasks.allSatisfy { $0.taskId == RoomTask.mockId })
	}

	@Test func fetchAllForTask_returnsEmptyForUnknownTaskId() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		let tasks = try manager.fetchAll(for: UUID())
		#expect(tasks.isEmpty)
	}

	@Test func fetchAllForRoom_returnsHistoricalDomainModels() throws {
		let repo = MockCompletedTaskRepository()
		let roomId = UUID()
		repo.items = [
			CompletedTaskEntity(taskId: UUID(), roomId: roomId),
			CompletedTaskEntity(taskId: UUID(), roomId: UUID())
		]
		let manager = CompletedTaskManager(repository: repo)

		let tasks = try manager.fetchAll(forRoomId: roomId)

		#expect(tasks.count == 1)
		#expect(tasks.first?.roomId == roomId)
	}

	// MARK: - save

	@Test(.tags(.adding)) func save_persistsNewEntry() throws {
		let repo = MockCompletedTaskRepository()
		repo.items = []
		let manager = CompletedTaskManager(repository: repo)
		let entry = CompletedTask(
			id: UUID(),
			taskId: RoomTask.mockId,
			completedAt: .mock,
			measuredDuration: 30
		)
		try manager.save(entry)
		let all = try manager.fetchAll()
		#expect(all.contains { $0.id == entry.id })
	}

	@Test(.tags(.adding)) func save_upsertsExistingEntry() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		var entry = try #require(CompletedTask.mocks.first)
		entry = CompletedTask(
			id: entry.id,
			taskId: entry.taskId,
			completedAt: entry.completedAt,
			measuredDuration: 77
		)
		try manager.save(entry)
		let all = try manager.fetchAll()
		let found = all.first { $0.id == entry.id }
		#expect(found?.measuredDuration == 77)
	}

	// MARK: - delete

	@Test(.tags(.deleting)) func delete_removesEntry() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		let entry = try #require(CompletedTask.mocks.first)
		let countBefore = try manager.fetchAll().count
		try manager.delete(entry)
		let countAfter = try manager.fetchAll().count
		#expect(countAfter == countBefore - 1)
	}

	@Test(.tags(.deleting)) func delete_doesNotAffectOtherEntries() throws {
		let manager = CompletedTaskManager(repository: MockCompletedTaskRepository())
		let entry = try #require(CompletedTask.mocks.first)
		try manager.delete(entry)
		let remaining = try manager.fetchAll()
		#expect(!remaining.contains { $0.id == entry.id })
	}
}
