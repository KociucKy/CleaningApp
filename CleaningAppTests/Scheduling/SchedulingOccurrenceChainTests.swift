import Foundation
import Testing
@testable import CleaningApp

// MARK: - SchedulingOccurrenceChainTests

@Suite(.tags(.home, .critical))
@MainActor
struct SchedulingOccurrenceChainTests {
    private let analyzer = SchedulingOccurrenceAnalyzer()
    private let service = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test(arguments: [ScheduledTaskStatus.planned, .completed, .skipped])
    func successorResolvesEarlierPostponement(status: ScheduledTaskStatus) throws {
        let taskID = UUID()
        let original = try occurrence(taskID: taskID, day: 19, status: .postponed)
        let successor = try occurrence(taskID: taskID, day: 20, status: status, sourceID: original.id)

        #expect(analyzer.backlogOccurrences(in: [original, successor]).isEmpty)
    }

    @Test func onlyUnresolvedEndOfChainIsBacklog() throws {
        let taskID = UUID()
        let first = try occurrence(taskID: taskID, day: 19, status: .postponed)
        let second = try occurrence(taskID: taskID, day: 20, status: .postponed, sourceID: first.id)
        let third = try occurrence(taskID: taskID, day: 21, status: .postponed, sourceID: second.id)

        #expect(analyzer.backlogOccurrences(in: [first, second, third]) == [third])

        let completed = try occurrence(taskID: taskID, day: 22, status: .completed, sourceID: third.id)
        #expect(analyzer.backlogOccurrences(in: [first, second, third, completed]).isEmpty)
    }

    @Test func skippedSuccessorPassesBacklogToItsUnplacedReplacement() throws {
        let taskID = UUID()
        let original = try occurrence(taskID: taskID, day: 19, status: .postponed)
        let skipped = try occurrence(taskID: taskID, day: 20, status: .skipped, sourceID: original.id)
        let replacement = try occurrence(taskID: taskID, day: 21, status: .postponed, sourceID: skipped.id)

        #expect(analyzer.backlogOccurrences(in: [original, skipped, replacement]) == [replacement])
    }

    @Test func cancelledSuccessorDoesNotHideUnresolvedLeaf() throws {
        let taskID = UUID()
        let original = try occurrence(taskID: taskID, day: 19, status: .postponed)
        let cancelled = try occurrence(taskID: taskID, day: 20, status: .cancelled, sourceID: original.id)

        #expect(analyzer.backlogOccurrences(in: [original, cancelled]) == [original])
        var restored = original
        restored.status = .planned
        #expect(analyzer.backlogOccurrences(in: [restored, cancelled]).isEmpty)
    }

    @Test func homeShowsOnlyUnresolvedBacklogLeaves() throws {
        let task = RoomTask(name: "Windows", roomId: UUID(), frequency: .weekly,
                            estimatedDuration: .fifteenMinutes)
        let moved = try occurrence(taskID: task.id, day: 19, status: .postponed)
        let completed = try occurrence(taskID: task.id, day: 20, status: .completed, sourceID: moved.id)
        let pending = try occurrence(taskID: task.id, day: 21, status: .postponed)
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(task: task, occurrences: [moved, completed, pending]),
            router: HomeTestRouter()
        )

        presenter.fetchAllRooms(today: try date(day: 25))

        #expect(presenter.backlogScheduledTaskCount == 1)
        #expect(presenter.backlogScheduledTaskRows.map(\.id) == [pending.id])
    }

    @Test func homeShowsBacklogOnlyWhenItsScheduledDayArrives() throws {
        let task = RoomTask(name: "Windows", roomId: UUID(), frequency: .weekly,
                            estimatedDuration: .fifteenMinutes)
        let skipped = try occurrence(taskID: task.id, day: 20, status: .skipped)
        let deferred = try occurrence(taskID: task.id, day: 21, status: .postponed, sourceID: skipped.id)
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(task: task, occurrences: [skipped, deferred]),
            router: HomeTestRouter()
        )

        presenter.fetchAllRooms(today: try date(day: 20))
        #expect(presenter.backlogScheduledTaskRows.isEmpty)
        #expect(presenter.backlogScheduledTaskCount == 0)

        presenter.fetchAllRooms(today: try date(day: 21))
        #expect(presenter.backlogScheduledTaskRows.map(\.id) == [deferred.id])
        #expect(presenter.backlogScheduledTaskCount == 1)
    }

    @Test func activeBacklogUsesLocalCalendarDaysAcrossDaylightSaving() throws {
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let previousEvening = try #require(localCalendar.date(from: DateComponents(
            year: 2026, month: 3, day: 28, hour: 23, minute: 59
        )))
        let startOfDay = try #require(localCalendar.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        let lateOnDay = try #require(localCalendar.date(from: DateComponents(
            year: 2026, month: 3, day: 29, hour: 23
        )))
        let pending = ScheduledTask(taskId: UUID(), scheduledDate: lateOnDay, status: .postponed)

        #expect(service.activeBacklogOccurrences(in: [pending], asOf: previousEvening, calendar: localCalendar).isEmpty)
        #expect(service.activeBacklogOccurrences(in: [pending], asOf: startOfDay, calendar: localCalendar) == [pending])
    }

    @Test func homeBacklogCountMatchesVisibleRowsForMissingTasks() throws {
        let task = RoomTask(name: "Windows", roomId: UUID(), frequency: .weekly,
                            estimatedDuration: .fifteenMinutes)
        let missingTaskOccurrence = try occurrence(taskID: UUID(), day: 19, status: .postponed)
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(task: task, occurrences: [missingTaskOccurrence]),
            router: HomeTestRouter()
        )

        presenter.fetchAllRooms(today: try date(day: 20))

        #expect(presenter.backlogScheduledTaskRows.isEmpty)
        #expect(presenter.backlogScheduledTaskCount == 0)
    }

    @Test func completedSuccessorDoesNotResurrectBacklogOnRefresh() throws {
        let today = try date(day: 25)
        let task = RoomTask(
            name: "Windows",
            roomId: UUID(),
            frequency: .everyXMonths(3),
            estimatedDuration: .fifteenMinutes,
            createdAt: try date(day: 1)
        )
        let original = try occurrence(taskID: task.id, day: 19, status: .postponed)
        let completed = try occurrence(taskID: task.id, day: 20, status: .completed, sourceID: original.id)
        let completion = CompletedTask(
            taskId: task.id, scheduledTaskId: completed.id, completedAt: completed.scheduledDate
        )
        let input = SchedulingInput(
            tasks: [task],
            scheduledTasks: [original, completed],
            completedTasks: [completion],
            skippedTasks: [],
            today: today,
            dailyLimit: 30,
            calendar: calendar
        )

        #expect(service.makeMutation(input: input).occurrencesToCreate.isEmpty)
        #expect(service.makeMutation(input: input).occurrencesToCreate.isEmpty)
    }

    @Test func repeatedRescheduleThenCompletionDoesNotResurrectWork() throws {
        let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
        let taskManager = RoomTaskManager(taskRepository: MockRoomTaskRepository(items: []),
                                          roomRepository: MockRoomRepository(items: [room]))
        let scheduledRepository = MockScheduledTaskRepository()
        let scheduled = ScheduledTaskManager(repository: scheduledRepository)
        let task = RoomTask(name: "Windows", roomId: room.id, frequency: .everyXMonths(3),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(day: 1))
        try taskManager.save(task)
        let original = try occurrence(taskID: task.id, day: 19, status: .planned)
        try scheduled.save(original)
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: taskManager,
            scheduledRepository: scheduledRepository,
            completedRepository: MockCompletedTaskRepository(items: []),
            skippedRepository: MockSkippedTaskRepository(),
            calendar: calendar
        )

        try coordinator.reschedule(
            scheduledTaskId: original.id, for: date(day: 20), rescheduledAt: date(day: 19), dailyLimit: 30
        )
        let first = try #require(try scheduled.fetchAll().first { $0.sourceOccurrenceId == original.id })
        try coordinator.reschedule(
            scheduledTaskId: first.id, for: date(day: 21), rescheduledAt: date(day: 19), dailyLimit: 30
        )
        let second = try #require(try scheduled.fetchAll().first { $0.sourceOccurrenceId == first.id })
        try coordinator.complete(scheduledTaskId: second.id, completedAt: date(day: 21), recordedAt: date(day: 21))
        _ = try coordinator.refresh(today: date(day: 22), dailyLimit: 30)
        _ = try coordinator.refresh(today: date(day: 22), dailyLimit: 30)

        let occurrences = try scheduled.fetchAll()
        #expect(occurrences.count == 3)
        #expect(analyzer.backlogOccurrences(in: occurrences).isEmpty)
    }

    @Test func unplacedBacklogRemainsUntilItCanBeScheduled() throws {
        let today = try date(day: 25)
        let task = RoomTask(name: "Windows", roomId: UUID(), frequency: .weekly,
                            estimatedDuration: .fifteenMinutes, createdAt: try date(day: 1))
        let blocker = RoomTask(name: "Blocker", roomId: UUID(), frequency: .weekly,
                               estimatedDuration: .thirtyMinutes, createdAt: try date(day: 1))
        let backlog = try occurrence(taskID: task.id, day: 19, status: .postponed)
        let reservation = try occurrence(taskID: blocker.id, day: 25, status: .planned)
        let blocked = input(tasks: [task, blocker], occurrences: [backlog, reservation], today: today)
        #expect(service.makeMutation(input: blocked).occurrencesToCreate.isEmpty)

        let available = input(tasks: [task], occurrences: [backlog], today: today)
        let first = service.makeMutation(input: available)
        let successor = try #require(first.occurrencesToCreate.first)
        #expect(successor.sourceOccurrenceId == backlog.id)
        let refreshed = input(tasks: [task], occurrences: [backlog, successor], today: today)
        #expect(service.makeMutation(input: refreshed).occurrencesToCreate.isEmpty)
    }

    @Test func invalidChainsDoNotGenerateWork() throws {
        let task = RoomTask(name: "Windows", roomId: UUID(), frequency: .daily,
                            estimatedDuration: .fifteenMinutes, createdAt: try date(day: 1))
        let firstID = UUID()
        let secondID = UUID()
        let first = try occurrence(id: firstID, taskID: task.id, day: 19, status: .postponed, sourceID: secondID)
        let second = try occurrence(id: secondID, taskID: task.id, day: 20, status: .postponed, sourceID: firstID)
        let today = try date(day: 25)
        let horizon = service.makeHorizon(today: today, calendar: calendar)
        let analysis = analyzer.analyze(scheduledTasks: [first, second], horizon: horizon, calendar: calendar)
        #expect(analysis.invalidTaskIDs == [task.id])
        #expect(analysis.backlogOccurrences.isEmpty)
        let cyclicInput = input(tasks: [task], occurrences: [first, second], today: today)
        #expect(service.makeMutation(input: cyclicInput).occurrencesToCreate.isEmpty)

        let parent = try occurrence(taskID: task.id, day: 19, status: .postponed)
        let child = try occurrence(taskID: task.id, day: 20, status: .planned, sourceID: parent.id)
        let otherChild = try occurrence(taskID: task.id, day: 21, status: .postponed, sourceID: parent.id)
        let branch = analyzer.analyze(scheduledTasks: [parent, child, otherChild], horizon: horizon, calendar: calendar)
        #expect(branch.invalidTaskIDs == [task.id])
        #expect(branch.backlogOccurrences.isEmpty)
    }

    private func input(tasks: [RoomTask], occurrences: [ScheduledTask], today: Date) -> SchedulingInput {
        SchedulingInput(tasks: tasks, scheduledTasks: occurrences, completedTasks: [], skippedTasks: [],
                        today: today, dailyLimit: 30, calendar: calendar)
    }

    private func occurrence(
        id: UUID = UUID(), taskID: UUID, day: Int, status: ScheduledTaskStatus, sourceID: UUID? = nil
    ) throws -> ScheduledTask {
        ScheduledTask(
            id: id, taskId: taskID, scheduledDate: try date(day: day), status: status, sourceOccurrenceId: sourceID
        )
    }

    private func date(day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
    }

    private struct HomeTestInteractor: HomeInteractor {
        let task: RoomTask
        let occurrences: [ScheduledTask]
        var onboardingCompletionToken: Int { 0 }
        var scheduleRevision: Int { 0 }

		func ensureScheduleCurrent(today: Date) throws {}
        func fetchAllRooms() throws -> [Room] { [] }
        func fetchAllRoomTasks() throws -> [RoomTask] { [task] }
        func fetchAllScheduledTasks() throws -> [ScheduledTask] { occurrences }
        func activeBacklogOccurrences(in scheduledTasks: [ScheduledTask], asOf date: Date) -> [ScheduledTask] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            return SchedulingService().activeBacklogOccurrences(in: scheduledTasks, asOf: date, calendar: calendar)
        }
    }

    private struct HomeTestRouter: HomeRouter {
        func dismissScreen() {}
        func presentDevSettings() {}
        func showError(message: String) {}
    }
}
