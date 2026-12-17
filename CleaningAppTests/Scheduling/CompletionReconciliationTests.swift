import Foundation
import Testing
@testable import CleaningApp

// MARK: - CompletionReconciliationTests

@Suite(.tags(.home, .rooms, .critical))
@MainActor
struct CompletionReconciliationTests {
    @Test func roomsCompletionMatchesPlannedOccurrenceOnTheSameDay() throws {
        let fixture = try Fixture()
        let planned = try fixture.addOccurrence(day: 20)
        let future = try fixture.addOccurrence(day: 24)
        let item = CompletedTask(taskId: fixture.task.id, completedAt: try fixture.date(day: 20))

        try fixture.service.record(item, recordedAt: fixture.now)

        let saved = try #require(try fixture.completions.fetchSingle(for: item.id))
        #expect(saved.scheduledTaskId == planned.id)
        #expect(saved.roomId == fixture.room.id)
        #expect(saved.taskName == fixture.task.name)
        #expect(try fixture.scheduled.fetchSingle(for: planned.id)?.status == .completed)
        #expect(try fixture.scheduled.fetchSingle(for: future.id)?.status == .planned)
        let presenter = fixture.presenter()
        presenter.fetchSchedule(today: fixture.now, calendar: fixture.calendar)
        #expect(presenter.tasks(for: .tuesday).map(\.id) == [planned.id])
        #expect(presenter.tasks(for: .tuesday).first?.status == .completed)
    }

    @Test func unscheduledCompletionMatchesNearestFutureOccurrence() throws {
        let fixture = try Fixture()
        let future = try fixture.addOccurrence(day: 24)
        let later = try fixture.addOccurrence(day: 25)
        let item = CompletedTask(taskId: fixture.task.id, completedAt: fixture.now)
        try fixture.service.record(item, recordedAt: fixture.now)
        #expect(try fixture.completions.fetchSingle(for: item.id)?.scheduledTaskId == future.id)
        #expect(try fixture.scheduled.fetchSingle(for: future.id)?.status == .completed)
        #expect(try fixture.scheduled.fetchSingle(for: later.id)?.status == .planned)

        let presenter = fixture.presenter()
        presenter.fetchSchedule(today: fixture.now, calendar: fixture.calendar)
        let row = try #require(presenter.tasks(for: .thursday).first)
        #expect(row.id == future.id)
        #expect(row.status == .completed)
        #expect(presenter.tasks(for: .saturday).isEmpty)
        #expect(presenter.tasks(for: .sunday).map(\.id) == [later.id])

        presenter.uncomplete(row, uncompletedAt: fixture.now)
        #expect(try fixture.completions.fetchSingle(for: item.id)?.id == nil)
        #expect(try fixture.scheduled.fetchSingle(for: future.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSingle(for: later.id)?.status == .planned)
    }

    @Test func completionWithoutFuturePlanAppearsAndCanBeRemoved() throws {
        let fixture = try Fixture()
        let overdue = try fixture.addOccurrence(day: 21)
        let item = CompletedTask(taskId: fixture.task.id, completedAt: fixture.now)
        try fixture.service.record(item, recordedAt: fixture.now)
        #expect(try fixture.completions.fetchSingle(for: item.id)?.scheduledTaskId == nil)

        let presenter = fixture.presenter()
        presenter.fetchSchedule(today: fixture.now, calendar: fixture.calendar)
        let row = try #require(presenter.tasks(for: .thursday).first)
        #expect(row.historyOnlyCompletionID == item.id)
        #expect(row.status == .completed)

        presenter.uncomplete(row, uncompletedAt: fixture.now)
        #expect(try fixture.completions.fetchSingle(for: item.id)?.id == nil)
        #expect(try fixture.scheduled.fetchSingle(for: overdue.id)?.status == .planned)
    }

    @Test func scheduleRefreshDoesNotPlanACompletedTaskAgainOnTheSameDay() throws {
        let fixture = try Fixture()
        let item = CompletedTask(taskId: fixture.task.id, completedAt: fixture.now)
        try fixture.service.record(item, recordedAt: fixture.now)
        let mutation = SchedulingService().makeMutation(input: SchedulingInput(
            tasks: [fixture.task], scheduledTasks: [], completedTasks: try fixture.completions.fetchAll(),
            skippedTasks: [], today: fixture.now, dailyLimit: 30, calendar: fixture.calendar
        ))

        #expect(!mutation.occurrencesToCreate.contains {
            $0.taskId == fixture.task.id && fixture.calendar.isDate($0.scheduledDate, inSameDayAs: fixture.now)
        })
        #expect(mutation.occurrencesToCreate.count == 3)
    }

    @Test func editingCompletionMovesDisplayedDayButPreservesPlanForUndo() throws {
        let fixture = try Fixture()
        let future = try fixture.addOccurrence(day: 24)
        try fixture.coordinator.complete(scheduledTaskId: future.id, completedAt: fixture.now)
        let saved = try #require(fixture.completions.fetchAll().first)
        let edited = CompletedTask(id: saved.id, taskId: saved.taskId, completedAt: try fixture.date(day: 21))

        try fixture.service.edit(edited, editedAt: fixture.now)

        let updated = try #require(try fixture.completions.fetchSingle(for: saved.id))
        #expect(updated.scheduledTaskId == future.id)
        #expect(updated.taskName == fixture.task.name)
        #expect(try fixture.scheduled.fetchSingle(for: future.id)?.scheduledDate == future.scheduledDate)
        let presenter = fixture.presenter()
        presenter.fetchSchedule(today: fixture.now, calendar: fixture.calendar)
        #expect(presenter.tasks(for: .wednesday).map(\.id) == [future.id])
        #expect(presenter.tasks(for: .saturday).isEmpty)

        _ = try fixture.coordinator.uncomplete(scheduledTaskId: future.id, uncompletedAt: fixture.now, dailyLimit: 30)
        let restored = try #require(try fixture.scheduled.fetchSingle(for: future.id))
        #expect(restored.status == .planned)
        #expect(restored.scheduledDate == future.scheduledDate)
        #expect(try fixture.completions.fetchAll().isEmpty)
    }

    @Test func completionMovedAcrossWeekBoundaryAppearsOnlyOnItsCompletionDay() throws {
        let fixture = try Fixture()
        let scheduledThisWeek = try fixture.addOccurrence(day: 24)
        try fixture.coordinator.complete(scheduledTaskId: scheduledThisWeek.id, completedAt: fixture.date(day: 17))
        let scheduledEarlier = try fixture.addOccurrence(day: 10)
        try fixture.coordinator.complete(scheduledTaskId: scheduledEarlier.id, completedAt: fixture.date(day: 20))

        let presenter = fixture.presenter()
        presenter.fetchSchedule(today: fixture.now, calendar: fixture.calendar)

        #expect(presenter.tasks(for: .saturday).isEmpty)
        #expect(presenter.tasks(for: .tuesday).map(\.id) == [scheduledEarlier.id])
    }

    @Test func editingAnUnscheduledCompletionMovesItsScheduleEntry() throws {
        let fixture = try Fixture()
        let item = CompletedTask(taskId: fixture.task.id, completedAt: fixture.now)
        try fixture.service.record(item, recordedAt: fixture.now)
        let edited = CompletedTask(id: item.id, taskId: fixture.task.id, completedAt: try fixture.date(day: 20))
        try fixture.service.edit(edited, editedAt: fixture.now)

        let presenter = fixture.presenter()
        presenter.fetchSchedule(today: fixture.now, calendar: fixture.calendar)
        #expect(presenter.tasks(for: .tuesday).first?.historyOnlyCompletionID == item.id)
        #expect(presenter.tasks(for: .thursday).isEmpty)
        #expect(try fixture.scheduled.fetchAll().isEmpty)
    }

    @Test func futureCompletionIsRejectedWithoutWriting() throws {
        let fixture = try Fixture()
        let planned = try fixture.addOccurrence(day: 24)
        let item = CompletedTask(taskId: fixture.task.id, completedAt: try fixture.date(day: 24))
        #expect(throws: CleaningScheduleCoordinatorError.completionDateInFuture) {
            try fixture.service.record(item, recordedAt: fixture.now)
        }
        #expect(try fixture.completions.fetchAll().isEmpty)
        #expect(try fixture.scheduled.fetchSingle(for: planned.id)?.status == .planned)
    }

    @Test func failedTransactionDoesNotCompletePlannedWork() throws {
        let fixture = try Fixture()
        let planned = try fixture.addOccurrence(day: 22)
        let item = CompletedTask(taskId: fixture.task.id, completedAt: fixture.now)
        let service = fixture.makeService(transaction: FailingTransaction())
        #expect(throws: TestError.failed) { try service.record(item, recordedAt: fixture.now) }
        #expect(try fixture.scheduled.fetchSingle(for: planned.id)?.status == .planned)
        #expect(try fixture.completions.fetchAll().isEmpty)
    }

    @Test func coreInteractorRecordsRoomsCompletionInScheduleAndActivityLog() throws {
        let container = Dependencies(config: .mock).dependencyContainer
        let rooms = try #require(container.resolve(RoomManager.self))
        let tasks = try #require(container.resolve(RoomTaskManager.self))
        let scheduled = try #require(container.resolve(ScheduledTaskManager.self))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)
        try rooms.save(room)
        try tasks.save(task)
        let now = Date()
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: Calendar.current.startOfDay(for: now))
        try scheduled.save(occurrence)
        let interactor = CoreInteractor(container: container)

        try interactor.saveCompletedTask(CompletedTask(taskId: task.id, completedAt: now))

        let activity = try interactor.fetchCompletedTasks(forRoomId: room.id, limit: 50, offset: 0)
        #expect(activity.first?.scheduledTaskId == occurrence.id)
        let presenter = SchedulePresenter(interactor: interactor, router: ScheduleTestRouter())
        presenter.fetchSchedule(today: now)
        let day = ScheduleWeekday(date: now, calendar: .current)
        #expect(presenter.tasks(for: day).contains { $0.id == occurrence.id && $0.status == .completed })
    }

    private enum TestError: Error { case failed }

    private struct FailingTransaction: CompletionTransactionRepository {
        func apply(schedule: ScheduleMutation, inserting: CompletedTask?, deleting: CompletedTask?,
                   updating: CompletedTask?) throws { throw TestError.failed }
    }

    @MainActor
    private final class Fixture {
        let calendar: Calendar
        let now: Date
        let room: Room
        let task: RoomTask
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completions: CompletedTaskManager
        let transaction: MockCompletionTransactionRepository
        let service: CompletionReconciliationService
        let coordinator: CleaningScheduleCoordinator

        init() throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 12)))
            let roomEntity = RoomEntity(name: "Kitchen", icon: "Kitchen")
            let roomRepository = MockRoomRepository(items: [roomEntity])
            let tasks = RoomTaskManager(
                taskRepository: MockRoomTaskRepository(items: []), roomRepository: roomRepository
            )
            let task = RoomTask(name: "Counters", roomId: roomEntity.id, frequency: .daily,
                                estimatedDuration: .fifteenMinutes, createdAt: now)
            let scheduledRepository = MockScheduledTaskRepository()
            let completedRepository = MockCompletedTaskRepository(items: [])
            let skippedRepository = MockSkippedTaskRepository()
            let scheduled = ScheduledTaskManager(repository: scheduledRepository)
            let completions = CompletedTaskManager(repository: completedRepository)
            let transaction = MockCompletionTransactionRepository(
                scheduledRepository: scheduledRepository, completedRepository: completedRepository
            )
            try tasks.save(task)
            self.calendar = calendar
            self.now = now
            room = RoomMapper().toDomain(roomEntity)
            self.task = task
            self.tasks = tasks
            self.scheduled = scheduled
            self.completions = completions
            self.transaction = transaction
            service = CompletionReconciliationService(
                roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completions,
                completionTransaction: transaction, calendar: calendar
            )
            coordinator = CleaningScheduleCoordinator(
                roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completions,
                skippedTaskManager: SkippedTaskManager(repository: skippedRepository),
                completionTransaction: transaction,
                skipTransaction: MockSkipTransactionRepository(
                    scheduledRepository: scheduledRepository, skippedRepository: skippedRepository
                ),
                calendar: calendar
            )
        }

        func date(day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
        }

        func addOccurrence(day: Int) throws -> ScheduledTask {
            let occurrence = ScheduledTask(taskId: task.id, scheduledDate: try date(day: day))
            try scheduled.save(occurrence)
            return occurrence
        }

        func makeService(transaction: any CompletionTransactionRepository) -> CompletionReconciliationService {
            CompletionReconciliationService(roomTaskManager: tasks, scheduledTaskManager: scheduled,
                                            completedTaskManager: completions, completionTransaction: transaction,
                                            calendar: calendar)
        }

        func presenter() -> SchedulePresenter {
            SchedulePresenter(interactor: ScheduleTestInteractor(fixture: self), router: ScheduleTestRouter())
        }
    }

    private struct ScheduleTestInteractor: ScheduleInteractor {
        let fixture: Fixture
        func ensureScheduleCurrent(today: Date) throws {}
        func fetchAllRooms() throws -> [Room] { [fixture.room] }
        func fetchAllRoomTasks() throws -> [RoomTask] { [fixture.task] }
        func fetchAllScheduledTasks() throws -> [ScheduledTask] { try fixture.scheduled.fetchAll() }
        func fetchScheduleCompletions(from start: Date, until end: Date, occurrenceIDs: [UUID]) throws
            -> [CompletedTask] {
            try fixture.completions.fetchForSchedule(from: start, until: end, occurrenceIDs: occurrenceIDs)
        }
        func deleteHistoryOnlyCompletion(id: UUID) throws { try fixture.service.deleteHistoryOnly(id: id) }
        func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
            SchedulingOccurrenceAnalyzer().backlogOccurrences(in: scheduledTasks)
        }
        func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws {
            try fixture.coordinator.complete(
                scheduledTaskId: id, completedAt: completedAt, measuredDuration: measuredDuration
            )
        }
        func uncompleteScheduledTask(id: UUID, uncompletedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            try fixture.coordinator.uncomplete(
                scheduledTaskId: id, uncompletedAt: uncompletedAt, dailyLimit: dailyLimit
            )
        }
        func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            ScheduleMutation()
        }
        func rescheduleScheduledTask(id: UUID, for scheduledDate: Date, rescheduledAt: Date) throws {}
        func undoRescheduleScheduledTask(id: UUID, restoredAt: Date) throws {}
        func undoSkipScheduledTask(id: UUID, restoredAt: Date) throws {}
        func endScheduleDay(endedAt: Date, dailyLimit: Int) throws -> ScheduleMutation { ScheduleMutation() }
        func refreshSchedule(today: Date, dailyLimit: Int) throws -> ScheduleMutation { ScheduleMutation() }
        func dailyScheduleLimit() -> Int { 30 }
    }

    private struct ScheduleTestRouter: ScheduleRouter {
        func showError(message: String) {}
    }
}
