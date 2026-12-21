import Foundation
import Testing
@testable import CleaningApp

// MARK: - CleaningScheduleCoordinatorTests

@Suite(.tags(.home))
@MainActor
struct CleaningScheduleCoordinatorTests {
    // MARK: - Properties

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    // MARK: - Tests

    @Test func refresh_persistsScheduleMutation() throws {
        let today = try makeDate(day: 25)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let roomRepository = MockRoomRepository(items: [room])
        let roomTaskRepository = MockRoomTaskRepository(items: [])
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let roomTaskManager = RoomTaskManager(
            taskRepository: roomTaskRepository,
            roomRepository: roomRepository
        )
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let task = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        try roomTaskManager.save(task)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: MockCompletedTaskRepository(),
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        let mutation = try coordinator.refresh(today: today, dailyLimit: 30)

        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(try scheduledTaskManager.fetchAll().count == 1)
        #expect(try scheduledTaskManager.fetchAll().first?.taskId == task.id)
    }

    @Test func complete_updatesOccurrenceAndCreatesLinkedHistory() throws {
        let completedAt = try makeDate(day: 25)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let roomRepository = MockRoomRepository(items: [room])
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: roomRepository
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let completedTaskRepository = MockCompletedTaskRepository(items: [])
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let completedTaskManager = CompletedTaskManager(repository: completedTaskRepository)
        let task = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        let occurrence = ScheduledTask(
            taskId: task.id,
            scheduledDate: completedAt,
            createdAt: completedAt,
            updatedAt: completedAt
        )
        try roomTaskManager.save(task)
        try scheduledTaskManager.save(occurrence)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: completedTaskRepository,
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        try coordinator.complete(
            scheduledTaskId: occurrence.id,
            completedAt: completedAt,
            recordedAt: completedAt,
            measuredDuration: 18
        )

        #expect(try scheduledTaskManager.fetchSingle(for: occurrence.id)?.status == .completed)
        let completedTasks = try completedTaskManager.fetchAll()
        #expect(completedTasks.count == 1)
        #expect(completedTasks.first?.taskId == task.id)
        #expect(completedTasks.first?.roomId == room.id)
        #expect(completedTasks.first?.roomName == room.name)
        #expect(completedTasks.first?.taskName == task.name)
        #expect(completedTasks.first?.scheduledTaskId == occurrence.id)
        #expect(completedTasks.first?.completedAt == completedAt)
        #expect(completedTasks.first?.measuredDuration == 18)
    }

    @Test func uncomplete_restoresOccurrenceAndDeletesLinkedHistory() throws {
        let today = try makeDate(day: 25)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: MockRoomRepository(items: [room])
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let completedTaskRepository = MockCompletedTaskRepository(items: [])
        let completedTaskManager = CompletedTaskManager(repository: completedTaskRepository)
        let occurrence = ScheduledTask(
            taskId: UUID(),
            scheduledDate: today,
            status: .completed,
            createdAt: today,
            updatedAt: today
        )
        let completedTask = CompletedTask(
            taskId: occurrence.taskId,
            scheduledTaskId: occurrence.id,
            completedAt: today
        )
        try scheduledTaskManager.save(occurrence)
        try completedTaskManager.save(completedTask)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: completedTaskRepository,
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        try coordinator.uncomplete(
            scheduledTaskId: occurrence.id,
            uncompletedAt: today,
            dailyLimit: 30
        )

        #expect(try scheduledTaskManager.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try completedTaskManager.fetchAll().isEmpty)
    }

    @Test func uncomplete_todayDoesNotFillNewlyAvailableCapacity() throws {
        let today = try makeDate(day: 25)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let restoredTask = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        let generalPoolTask = RoomTask(
            name: "Clean sink",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: MockRoomRepository(items: [room])
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let completedTaskRepository = MockCompletedTaskRepository(items: [])
        let completedTaskManager = CompletedTaskManager(repository: completedTaskRepository)
        let occurrence = ScheduledTask(
            taskId: restoredTask.id,
            scheduledDate: today,
            status: .completed,
            createdAt: today,
            updatedAt: today
        )
        try roomTaskManager.save(restoredTask)
        try roomTaskManager.save(generalPoolTask)
        try scheduledTaskManager.save(occurrence)
        try completedTaskManager.save(
            CompletedTask(
                taskId: restoredTask.id,
                scheduledTaskId: occurrence.id,
                completedAt: today
            )
        )
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: completedTaskRepository,
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        let mutation = try coordinator.uncomplete(
            scheduledTaskId: occurrence.id,
            uncompletedAt: today,
            dailyLimit: 30
        )

        #expect(mutation == ScheduleMutation())
        #expect(try scheduledTaskManager.fetchAll().map(\.taskId) == [restoredTask.id])
    }

    @Test func uncomplete_movesElapsedOccurrenceIntoTodaysPlan() throws {
        let yesterday = try makeDate(day: 24)
        let today = try makeDate(day: 25)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let task = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .weekly,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: MockRoomRepository(items: [room])
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let completedTaskRepository = MockCompletedTaskRepository(items: [])
        let completedTaskManager = CompletedTaskManager(repository: completedTaskRepository)
        let occurrence = ScheduledTask(
            taskId: task.id,
            scheduledDate: yesterday,
            status: .completed,
            createdAt: yesterday,
            updatedAt: yesterday
        )
        try roomTaskManager.save(task)
        try scheduledTaskManager.save(occurrence)
        try completedTaskManager.save(
            CompletedTask(
                taskId: task.id,
                scheduledTaskId: occurrence.id,
                completedAt: yesterday
            )
        )
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: completedTaskRepository,
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        let mutation = try coordinator.uncomplete(
            scheduledTaskId: occurrence.id,
            uncompletedAt: today,
            dailyLimit: 30
        )

        #expect(try scheduledTaskManager.fetchSingle(for: occurrence.id)?.status == .postponed)
        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(mutation.occurrencesToCreate.first?.scheduledDate == today)
        #expect(mutation.occurrencesToCreate.first?.sourceOccurrenceId == occurrence.id)
        #expect(try completedTaskManager.fetchAll().isEmpty)
    }

    @Test func skip_createsLinkedSuccessorNoEarlierThanTomorrow() throws {
        let skippedAt = try makeDate(day: 25)
        let expectedSuccessorDate = try makeDate(day: 26)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let roomRepository = MockRoomRepository(items: [room])
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: roomRepository
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let skippedTaskRepository = MockSkippedTaskRepository()
        skippedTaskRepository.items = []
        let skippedTaskManager = SkippedTaskManager(repository: skippedTaskRepository)
        let task = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .daily,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        let occurrence = ScheduledTask(
            taskId: task.id,
            scheduledDate: skippedAt,
            createdAt: skippedAt,
            updatedAt: skippedAt
        )
        try roomTaskManager.save(task)
        try scheduledTaskManager.save(occurrence)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: MockCompletedTaskRepository(items: []),
            skippedTaskManager: skippedTaskManager,
            calendar: calendar
        )

        let mutation = try coordinator.skip(
            scheduledTaskId: occurrence.id,
            skippedAt: skippedAt,
            dailyLimit: 30
        )

        #expect(try scheduledTaskManager.fetchSingle(for: occurrence.id)?.status == .skipped)
        #expect(try skippedTaskManager.fetchAll().first?.scheduledTaskId == occurrence.id)
        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(mutation.occurrencesToCreate.first?.status == .planned)
        #expect(mutation.occurrencesToCreate.first?.sourceOccurrenceId == occurrence.id)
        #expect(mutation.occurrencesToCreate.first?.scheduledDate == expectedSuccessorDate)
    }

    @Test func undoSkip_restoresOriginalAndCancelsSuccessor() throws {
        let today = try makeDate(day: 25)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: MockRoomRepository(items: [room])
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let skippedTaskRepository = MockSkippedTaskRepository()
        skippedTaskRepository.items = []
        let skippedTaskManager = SkippedTaskManager(repository: skippedTaskRepository)
        let original = ScheduledTask(
            taskId: UUID(),
            scheduledDate: today,
            status: .skipped,
            createdAt: today,
            updatedAt: today
        )
        let successor = ScheduledTask(
            taskId: original.taskId,
            scheduledDate: try makeDate(day: 26),
            sourceOccurrenceId: original.id,
            createdAt: today,
            updatedAt: today
        )
        let skippedTask = SkippedTask(
            taskId: original.taskId,
            scheduledTaskId: original.id,
            originalDate: original.originalScheduledDate,
            skippedAt: today
        )
        try scheduledTaskManager.save(original)
        try scheduledTaskManager.save(successor)
        try skippedTaskManager.save(skippedTask)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: MockCompletedTaskRepository(items: []),
            skippedTaskManager: skippedTaskManager,
            calendar: calendar
        )

        try coordinator.undoSkip(scheduledTaskId: original.id, restoredAt: today)

        #expect(try scheduledTaskManager.fetchSingle(for: original.id)?.status == .planned)
        #expect(try scheduledTaskManager.fetchSingle(for: successor.id)?.status == .cancelled)
        #expect(try skippedTaskManager.fetchAll().isEmpty)
    }

    @Test func reschedule_postponesOriginalAndCreatesOccurrenceOnSelectedDate() throws {
        let originalDate = try makeDate(day: 25)
        let selectedDate = try makeDate(day: 28)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let taskManager = RoomTaskManager(taskRepository: MockRoomTaskRepository(items: []),
                                          roomRepository: MockRoomRepository(items: [room]))
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes, createdAt: originalDate)
        try taskManager.save(task)
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let original = ScheduledTask(
            taskId: task.id,
            scheduledDate: originalDate,
            createdAt: originalDate,
            updatedAt: originalDate
        )
        try scheduledTaskManager.save(original)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: taskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: MockCompletedTaskRepository(),
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        try coordinator.reschedule(
            scheduledTaskId: original.id,
            for: selectedDate,
            rescheduledAt: originalDate,
            dailyLimit: 30
        )

        let occurrences = try scheduledTaskManager.fetchAll()
        let rescheduled = try #require(occurrences.first { $0.sourceOccurrenceId == original.id })
        #expect(try scheduledTaskManager.fetchSingle(for: original.id)?.status == .postponed)
        #expect(rescheduled.status == .planned)
        #expect(rescheduled.scheduledDate == selectedDate)
        #expect(rescheduled.originalScheduledDate == originalDate)
    }

    @Test func undoReschedule_restoresOriginalAndCancelsRescheduledOccurrence() throws {
        let originalDate = try makeDate(day: 25)
        let selectedDate = try makeDate(day: 28)
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let original = ScheduledTask(
            taskId: UUID(),
            scheduledDate: originalDate,
            status: .postponed,
            createdAt: originalDate,
            updatedAt: originalDate
        )
        let rescheduled = ScheduledTask(
            taskId: original.taskId,
            scheduledDate: selectedDate,
            originalScheduledDate: originalDate,
            sourceOccurrenceId: original.id,
            createdAt: originalDate,
            updatedAt: originalDate
        )
        try scheduledTaskManager.save(original)
        try scheduledTaskManager.save(rescheduled)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: RoomTaskManager(
                taskRepository: MockRoomTaskRepository(items: []),
                roomRepository: MockRoomRepository(items: [])
            ),
            scheduledRepository: scheduledTaskRepository,
            completedRepository: MockCompletedTaskRepository(),
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            calendar: calendar
        )

        try coordinator.undoReschedule(scheduledTaskId: original.id, restoredAt: originalDate)

        #expect(try scheduledTaskManager.fetchSingle(for: original.id)?.status == .planned)
        #expect(try scheduledTaskManager.fetchSingle(for: rescheduled.id)?.status == .cancelled)
    }

    @Test func endDay_postponesIncompleteWorkAndSchedulesOneSuccessor() throws {
        let endedAt = try makeDate(day: 25)
        let tomorrow = try makeDate(day: 26)
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let roomTaskManager = RoomTaskManager(
            taskRepository: MockRoomTaskRepository(items: []),
            roomRepository: MockRoomRepository(items: [room])
        )
        let scheduledTaskRepository = MockScheduledTaskRepository()
        let scheduledTaskManager = ScheduledTaskManager(repository: scheduledTaskRepository)
        let task = RoomTask(
            name: "Clean counters",
            roomId: room.id,
            frequency: .weekly,
            estimatedDuration: .fifteenMinutes,
            createdAt: try makeDate(day: 1)
        )
        let occurrence = ScheduledTask(
            taskId: task.id,
            scheduledDate: endedAt,
            createdAt: endedAt,
            updatedAt: endedAt
        )
        try roomTaskManager.save(task)
        try scheduledTaskManager.save(occurrence)
        let skippedTaskRepository = MockSkippedTaskRepository()
        skippedTaskRepository.items = []
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: roomTaskManager,
            scheduledRepository: scheduledTaskRepository,
            completedRepository: MockCompletedTaskRepository(items: []),
            skippedTaskManager: SkippedTaskManager(repository: skippedTaskRepository),
            calendar: calendar
        )

        let mutation = try coordinator.endDay(endedAt: endedAt, dailyLimit: 30)

        #expect(try scheduledTaskManager.fetchSingle(for: occurrence.id)?.status == .postponed)
        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(mutation.occurrencesToCreate.first?.sourceOccurrenceId == occurrence.id)
        #expect(mutation.occurrencesToCreate.first?.scheduledDate == tomorrow)
    }

    // MARK: - Private

    private func makeDate(day: Int) throws -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: TimeZone(secondsFromGMT: 0),
            year: 2026,
            month: 10,
            day: day
        )
        return try #require(calendar.date(from: components))
    }
}
