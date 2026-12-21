import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - RescheduleValidationTests

@Suite(.tags(.home, .critical))
@MainActor
struct RescheduleValidationTests {
    private let service = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func rejectsPastDayButAllowsToday() throws {
        let task = makeTask()
        let today = try date(20)
        let now = try #require(calendar.date(byAdding: .hour, value: 15, to: today))
        let input = makeInput(tasks: [task], today: now)

        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDateInPast) {
            try service.validateReschedule(task: task, targetDate: date(19), input: input)
        }
        #expect(throws: Never.self) {
            try service.validateReschedule(task: task, targetDate: today, input: input)
        }
    }

    @Test func rejectsSameTaskAlreadyPlannedOrCompletedOnTargetDay() throws {
        let task = makeTask()
        let target = try date(21)
        let planned = ScheduledTask(taskId: task.id, scheduledDate: target)
        let completion = CompletedTask(taskId: task.id, completedAt: target)

        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDuplicateTask) {
            try service.validateReschedule(task: task, targetDate: target,
                                           input: makeInput(tasks: [task], scheduled: [planned]))
        }
        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDuplicateTask) {
            try service.validateReschedule(task: task, targetDate: target,
                                           input: makeInput(tasks: [task], completed: [completion]))
        }
    }

    @Test func inactiveOccurrencesDoNotOccupyTargetDay() throws {
        let task = makeTask()
        let target = try date(21)
        let inactive = [ScheduledTaskStatus.cancelled, .skipped, .postponed].map {
            ScheduledTask(taskId: task.id, scheduledDate: target, status: $0)
        }

        #expect(throws: Never.self) {
            try service.validateReschedule(task: task, targetDate: target,
                                           input: makeInput(tasks: [task], scheduled: inactive))
        }
    }

    @Test func completedOccurrenceWithoutHistoryOccupiesItsScheduledDay() throws {
        let task = makeTask()
        let target = try date(21)
        let completed = ScheduledTask(taskId: task.id, scheduledDate: target, status: .completed)

        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDuplicateTask) {
            try service.validateReschedule(task: task, targetDate: target,
                                           input: makeInput(tasks: [task], scheduled: [completed]))
        }
    }

    @Test func earlyCompletionOccupiesActualDayRatherThanOriginalScheduledDay() throws {
        let task = makeTask()
        let target = try date(21)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: target, status: .completed)
        let completion = CompletedTask(taskId: task.id, scheduledTaskId: occurrence.id, completedAt: try date(20))

        #expect(throws: Never.self) {
            try service.validateReschedule(task: task, targetDate: target,
                                           input: makeInput(tasks: [task], scheduled: [occurrence],
                                                            completed: [completion]))
        }
    }

    @Test func capacityUsesLearnedDurationsAndSchedulerTolerance() throws {
        let target = try date(21)
        var task = makeTask(duration: .tenMinutes)
        var other = makeTask(duration: .fifteenMinutes)
        other.learnedDuration = 20
        let reservation = ScheduledTask(taskId: other.id, scheduledDate: target)
        task.learnedDuration = 12
        let allowed = makeInput(tasks: [task, other], scheduled: [reservation])
        #expect(throws: Never.self) {
            try service.validateReschedule(task: task, targetDate: target, input: allowed)
        }

        task.learnedDuration = 13
        let full = makeInput(tasks: [task, other], scheduled: [reservation])
        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDailyLimitExceeded) {
            try service.validateReschedule(task: task, targetDate: target, input: full)
        }
    }

    @Test func oversizedTasksRequireAnOtherwiseEmptyDay() throws {
        let target = try date(21)
        let long = makeTask(duration: .fortyFiveMinutes)
        let short = makeTask(duration: .fiveMinutes)
        let shortReservation = ScheduledTask(taskId: short.id, scheduledDate: target)
        let longReservation = ScheduledTask(taskId: long.id, scheduledDate: target)

        #expect(throws: Never.self) {
            try service.validateReschedule(task: long, targetDate: target, input: makeInput(tasks: [long]))
        }
        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDailyLimitExceeded) {
            try service.validateReschedule(task: long, targetDate: target,
                                           input: makeInput(tasks: [long, short], scheduled: [shortReservation]))
        }
        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDailyLimitExceeded) {
            try service.validateReschedule(task: short, targetDate: target,
                                           input: makeInput(tasks: [long, short], scheduled: [longReservation]))
        }
    }

    @Test func failsSafelyWhenAPlannedTaskCannotBeLoaded() throws {
        let task = makeTask()
        let target = try date(21)
        let orphan = ScheduledTask(taskId: UUID(), scheduledDate: target)

        #expect(throws: CleaningScheduleCoordinatorError.roomTaskNotFound) {
            try service.validateReschedule(task: task, targetDate: target,
                                           input: makeInput(tasks: [task], scheduled: [orphan]))
        }
    }

    @Test func rejectedMoveDoesNotChangeTheOccurrenceChain() throws {
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let tasks = RoomTaskManager(taskRepository: MockRoomTaskRepository(items: []),
                                    roomRepository: MockRoomRepository(items: [room]))
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes, createdAt: try date(1))
        let blocker = RoomTask(name: "Blocker", roomId: room.id, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: try date(1))
        try tasks.save(task)
        try tasks.save(blocker)
        let scheduledRepository = MockScheduledTaskRepository()
        let scheduled = ScheduledTaskManager(repository: scheduledRepository)
        let original = ScheduledTask(taskId: task.id, scheduledDate: try date(20))
        let target = ScheduledTask(taskId: blocker.id, scheduledDate: try date(21))
        try scheduled.save(original)
        try scheduled.save(target)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: tasks, scheduledRepository: scheduledRepository,
            completedRepository: MockCompletedTaskRepository(items: []),
            skippedTaskManager: SkippedTaskManager(repository: MockSkippedTaskRepository()), calendar: calendar
        )

        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDailyLimitExceeded) {
            try coordinator.reschedule(scheduledTaskId: original.id, for: date(21),
                                       rescheduledAt: date(20), dailyLimit: 30)
        }
        #expect(try scheduled.fetchSingle(for: original.id)?.status == .planned)
        #expect(try scheduled.fetchAll().count == 2)

        try coordinator.reschedule(scheduledTaskId: original.id, for: date(22),
                                   rescheduledAt: date(20), dailyLimit: 30)
        let occurrences = try scheduled.fetchAll()
        let expected = try date(22)
        #expect(try scheduled.fetchSingle(for: original.id)?.status == .postponed)
        #expect(occurrences.first(where: { $0.sourceOccurrenceId == original.id })?.scheduledDate == expected)
    }

    @Test func swiftDataPersistsValidMoveAndLeavesRejectedMoveUnchanged() throws {
        let container = try ModelContainer(
            for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
            CompletedTaskEntity.self, SkippedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let room = Room(name: "Kitchen", kind: .kitchen)
        let roomRepository = SwiftDataRoomRepository(container: container)
        try RoomManager(repository: roomRepository).save(room)
        let tasks = RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                    roomRepository: roomRepository)
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes, createdAt: try date(1))
        let blocker = RoomTask(name: "Blocker", roomId: room.id, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: try date(1))
        try tasks.save(task)
        try tasks.save(blocker)
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let original = ScheduledTask(taskId: task.id, scheduledDate: try date(20))
        try scheduled.save(original)
        try scheduled.save(ScheduledTask(taskId: blocker.id, scheduledDate: try date(21)))
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: tasks, scheduledTaskManager: scheduled,
            completedTaskManager: CompletedTaskManager(
                repository: SwiftDataCompletedTaskRepository(container: container)
            ),
            skippedTaskManager: SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container)),
            completionTransaction: CompletionTransactionManager(
                repository: SwiftDataCompletionTransactionRepository(container: container)
            ),
            skipTransaction: SkipTransactionManager(
                repository: SwiftDataSkipTransactionRepository(container: container)
            ), calendar: calendar
        )

        #expect(throws: CleaningScheduleCoordinatorError.rescheduleDailyLimitExceeded) {
            try coordinator.reschedule(scheduledTaskId: original.id, for: date(21),
                                       rescheduledAt: date(20), dailyLimit: 30)
        }
        let before = try ModelContext(container).fetch(FetchDescriptor<ScheduledTaskEntity>())
        #expect(before.count == 2)
        #expect(before.first(where: { $0.id == original.id })?.statusEncoded == ScheduledTaskStatus.planned.rawValue)

        try coordinator.reschedule(scheduledTaskId: original.id, for: date(22),
                                   rescheduledAt: date(20), dailyLimit: 30)
        let after = try ModelContext(container).fetch(FetchDescriptor<ScheduledTaskEntity>())
        #expect(after.count == 3)
        #expect(after.first(where: { $0.id == original.id })?.statusEncoded == ScheduledTaskStatus.postponed.rawValue)
        #expect(after.contains { $0.sourceOccurrenceId == original.id })
    }

    private func makeTask(duration: TaskDuration = .fifteenMinutes) -> RoomTask {
        RoomTask(name: "Task", roomId: UUID(), frequency: .daily, estimatedDuration: duration)
    }

    private func makeInput(
        tasks: [RoomTask], scheduled: [ScheduledTask] = [], completed: [CompletedTask] = [], today: Date? = nil
    ) -> SchedulingInput {
        SchedulingInput(tasks: tasks, scheduledTasks: scheduled, completedTasks: completed, skippedTasks: [],
                        today: today ?? Date(timeIntervalSince1970: 0), dailyLimit: 30, calendar: calendar)
    }

    private func date(_ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
    }
}
