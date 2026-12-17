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
        let repository = try #require(fixture.completions.mockRepository)
        repository.error = CleaningScheduleCoordinatorError.pendingPersistenceChanges

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try fixture.service.fetch(today: Date(), calendar: .current)
        }
    }

    @MainActor
    private struct Fixture {
        let rooms: RoomManager
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completions: CompletedTaskManager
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
            } else {
                roomRepository = MockRoomRepository(items: [])
                taskRepository = MockRoomTaskRepository(items: [])
                scheduledRepository = MockScheduledTaskRepository()
                completionRepository = MockCompletedTaskRepository(items: [])
            }
            rooms = RoomManager(repository: roomRepository)
            tasks = RoomTaskManager(taskRepository: taskRepository, roomRepository: roomRepository)
            scheduled = ScheduledTaskManager(repository: scheduledRepository)
            completions = CompletedTaskManager(repository: completionRepository)
            service = ScheduleReadService(rooms: rooms, tasks: tasks, scheduled: scheduled, completions: completions)
        }
    }
}
