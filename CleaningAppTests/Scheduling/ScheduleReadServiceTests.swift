import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - ScheduleReadServiceTests

@Suite(.tags(.home, .critical))
@MainActor
struct ScheduleReadServiceTests {
    @Test(arguments: [false, true])
    func readsCompletionsAcrossWeekBoundariesAndOmitsCarriedMarkers(useSwiftData: Bool) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        let lastWeek = try #require(calendar.date(byAdding: .day, value: -7, to: monday))
        let nextWeek = try #require(calendar.date(byAdding: .day, value: 7, to: monday))
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .monthly,
                            estimatedDuration: .fifteenMinutes)
        try fixture.rooms.save(room)
        try fixture.tasks.save(task)

        let movedIn = ScheduledTask(taskId: task.id, scheduledDate: lastWeek, status: .completed)
        let movedOut = ScheduledTask(taskId: task.id, scheduledDate: monday, status: .completed)
        let carry = ScheduledTask(taskId: task.id, scheduledDate: monday, originalScheduledDate: lastWeek,
                                  status: .postponed)
        let planned = ScheduledTask(taskId: task.id, scheduledDate: monday, originalScheduledDate: lastWeek,
                                    sourceOccurrenceId: carry.id)
        for occurrence in [movedIn, movedOut, carry, planned] { try fixture.scheduled.save(occurrence) }
        try fixture.completions.save(CompletedTask(taskId: task.id, scheduledTaskId: movedIn.id, completedAt: monday))
        try fixture.completions.save(CompletedTask(taskId: task.id, scheduledTaskId: movedOut.id,
                                                    completedAt: nextWeek))
        let historyOnly = CompletedTask(taskId: task.id, completedAt: monday)
        try fixture.completions.save(historyOnly)

        let snapshot = try fixture.service.fetch(today: monday, calendar: calendar)
        #expect(Set(snapshot.entries.map(\.id)) == [movedIn.id, planned.id, historyOnly.id])
        #expect(snapshot.entries.first { $0.id == movedIn.id }?.date == monday)
        #expect(snapshot.entries.first { $0.id == historyOnly.id }?.historyOnlyCompletionID == historyOnly.id)
        #expect(snapshot.hasUpcomingPlannedTasks)
    }

    @Test func registeredServiceIsAvailableToCoreInteractorAndPreview() throws {
        let dependencies = Dependencies(config: .mock).dependencyContainer
        let today = Date()
        _ = try CoreInteractor(container: dependencies).fetchScheduleSnapshot(today: today, calendar: .current)
        _ = try CoreInteractor(container: DevPreview.shared.container).fetchScheduleSnapshot(today: today,
                                                                                              calendar: .current)
    }

    @Test func propagatesCompletionReadErrors() throws {
        let fixture = try Fixture(useSwiftData: false)
        let repository = try #require(fixture.mockCompletionRepository)
        repository.error = CleaningScheduleCoordinatorError.pendingPersistenceChanges

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try fixture.service.fetch(today: Date(), calendar: .current)
        }
    }

    @Test(arguments: [false, true])
    func boundedReadMatchesFullHistoryForCrossWeekAndOrphanCompletions(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        let previous = try #require(calendar.date(byAdding: .day, value: -7, to: monday))
        let next = try #require(calendar.date(byAdding: .day, value: 7, to: monday))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)
        try fixture.rooms.save(room)
        try fixture.tasks.save(task)
        let movedIn = ScheduledTask(taskId: task.id, scheduledDate: previous, status: .completed)
        let movedOut = ScheduledTask(taskId: task.id, scheduledDate: monday, status: .completed)
        let unrelatedLinked = ScheduledTask(taskId: UUID(), scheduledDate: previous, status: .cancelled)
        let planned = ScheduledTask(taskId: task.id, scheduledDate: monday)
        for occurrence in [movedIn, movedOut, unrelatedLinked, planned] { try fixture.scheduled.save(occurrence) }
        for index in 0 ..< 250 {
            let date = try #require(calendar.date(byAdding: .day, value: -20 - index, to: monday))
            try fixture.scheduled.save(ScheduledTask(taskId: UUID(), scheduledDate: date, status: .completed))
        }
        let orphan = CompletedTask(taskId: task.id, scheduledTaskId: UUID(), completedAt: monday)
        for completion in [
            CompletedTask(taskId: task.id, scheduledTaskId: movedIn.id, completedAt: monday),
            CompletedTask(taskId: task.id, scheduledTaskId: movedOut.id, completedAt: next),
            CompletedTask(taskId: task.id, scheduledTaskId: unrelatedLinked.id, completedAt: monday),
            orphan
        ] { try fixture.completions.save(completion) }

        let actual = try fixture.service.fetch(today: monday, calendar: calendar)
        #expect(fixture.tracking.fullFetchCount == 0)
        let expected = try ScheduleReadService.makeSnapshot(input: ScheduleReadService.Input(
            today: monday, calendar: calendar, rooms: [room], tasks: [task],
            occurrences: try fixture.scheduled.fetchAll(), completions: try fixture.completions.fetchAll()
        ))

        #expect(states(actual) == states(expected))
        #expect(actual.hasUpcomingPlannedTasks == expected.hasUpcomingPlannedTasks)
        #expect(Set(actual.entries.map(\.id)) == [movedIn.id, planned.id, orphan.id])
    }

    @Test(arguments: [false, true])
    func visiblePostponedOccurrencesKeepFullChainValidation(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let today = Date()
        let occurrence = ScheduledTask(taskId: UUID(), scheduledDate: today, status: .postponed)
        try fixture.scheduled.save(occurrence)

        _ = try fixture.service.fetch(today: today, calendar: .current)

        #expect(fixture.tracking.fullFetchCount == 1)
    }

    @Test(arguments: [false, true])
    func boundedReadKeepsMoreThanOneBatchOfLinkedOccurrences(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date())
        let previous = try #require(calendar.date(byAdding: .day, value: -14, to: today))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)
        try fixture.rooms.save(room)
        try fixture.tasks.save(task)
        var ids = Set<UUID>()
        for _ in 0 ..< 205 {
            let occurrence = ScheduledTask(taskId: task.id, scheduledDate: previous, status: .completed)
            ids.insert(occurrence.id)
            try fixture.scheduled.save(occurrence)
            try fixture.completions.save(CompletedTask(taskId: task.id, scheduledTaskId: occurrence.id,
                                                       completedAt: today))
        }

        let snapshot = try fixture.service.fetch(today: today, calendar: calendar)

        #expect(Set(snapshot.entries.map(\.id)) == ids)
        #expect(fixture.tracking.fullFetchCount == 0)
    }

    private func states(_ snapshot: ScheduleReadSnapshot) -> [EntryState] {
        snapshot.entries.map {
            EntryState(id: $0.id, date: $0.date, status: $0.status, canUndo: $0.canUndoReschedule,
                       backlog: $0.isBacklog, historyID: $0.historyOnlyCompletionID)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    @MainActor
    private struct EntryState: Equatable {
        let id: UUID
        let date: Date
        let status: ScheduledTaskStatus
        let canUndo: Bool
        let backlog: Bool
        let historyID: UUID?
    }

    @MainActor
    private struct Fixture {
        let rooms: RoomManager
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completions: CompletedTaskManager
        let mockCompletionRepository: MockCompletedTaskRepository?
        let tracking: TrackingRepository
        let service: ScheduleReadService

        init(useSwiftData: Bool) throws {
            let roomRepository: any RoomRepository
            let taskRepository: any RoomTaskRepository
            let scheduledRepository: any ScheduledTaskRepository
            let completionRepository: any CompletedTaskRepository
            if useSwiftData {
                let container = try ModelContainer(
                    for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self, CompletedTaskEntity.self,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true)
                )
                roomRepository = SwiftDataRoomRepository(container: container)
                taskRepository = SwiftDataRoomTaskRepository(container: container)
                scheduledRepository = SwiftDataScheduledTaskRepository(container: container)
                completionRepository = SwiftDataCompletedTaskRepository(container: container)
                mockCompletionRepository = nil
            } else {
                roomRepository = MockRoomRepository(items: [])
                taskRepository = MockRoomTaskRepository(items: [])
                scheduledRepository = MockScheduledTaskRepository()
                let mock = MockCompletedTaskRepository(items: [])
                completionRepository = mock
                mockCompletionRepository = mock
            }
            rooms = RoomManager(repository: roomRepository)
            tasks = RoomTaskManager(taskRepository: taskRepository, roomRepository: roomRepository)
            tracking = TrackingRepository(base: scheduledRepository)
            scheduled = ScheduledTaskManager(repository: tracking)
            completions = CompletedTaskManager(repository: completionRepository)
            service = ScheduleReadService(rooms: rooms, tasks: tasks, scheduled: scheduled, completions: completions)
        }
    }

    @MainActor
    private final class TrackingRepository: ScheduledTaskRepository {
        private let base: any ScheduledTaskRepository
        private(set) var fullFetchCount = 0

        init(base: any ScheduledTaskRepository) { self.base = base }
        func fetchAll() throws -> [ScheduledTaskEntity] {
            fullFetchCount += 1
            return try base.fetchAll()
        }
        func fetchPlanned(before endDate: Date) throws -> [ScheduledTaskEntity] {
            try base.fetchPlanned(before: endDate)
        }
        func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTaskEntity] {
            try base.fetchAll(from: startDate, through: endDate)
        }
        func fetchAll(ids: [UUID], outsideStart startDate: Date, until endDate: Date) throws -> [ScheduledTaskEntity] {
            try base.fetchAll(ids: ids, outsideStart: startDate, until: endDate)
        }
        func fetchAll(for taskId: UUID) throws -> [ScheduledTaskEntity] { try base.fetchAll(for: taskId) }
        func fetchSingle(for id: UUID) throws -> ScheduledTaskEntity? { try base.fetchSingle(for: id) }
        func save(_ item: ScheduledTaskEntity) throws { try base.save(item) }
        func update(_ item: ScheduledTaskEntity) throws { try base.update(item) }
        func delete(_ item: ScheduledTaskEntity) throws { try base.delete(item) }
        func apply(updates: [ScheduledTaskEntity], insertions: [ScheduledTaskEntity]) throws {
            try base.apply(updates: updates, insertions: insertions)
        }
    }
}
