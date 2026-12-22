import Foundation
import Testing
@testable import CleaningApp

// MARK: - SchedulePresenterTests

@Suite(.tags(.home))
@MainActor
struct SchedulePresenterTests {
    // MARK: - Properties

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    // MARK: - Tests

    @Test func refreshSelectsTodayAndPreservesManualSelectionOnTheSameDay() throws {
        let tuesday = try makeDate(day: 20)
        let interactor = TestInteractor(scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: tuesday)])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.refreshSchedule(today: tuesday, calendar: calendar)
        #expect(presenter.selectedDay == .tuesday)
        presenter.selectedDay = .friday
        presenter.refreshSchedule(today: tuesday, calendar: calendar)
        #expect(presenter.selectedDay == .friday)
        presenter.refreshSchedule(today: tuesday, resetSelection: true, calendar: calendar)
        #expect(presenter.selectedDay == .tuesday)
    }

    @Test func refreshSelectsTheNewDayAfterAChangeOfDate() throws {
        let tuesday = try makeDate(day: 20)
        let wednesday = try makeDate(day: 21)
        let interactor = TestInteractor(scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: wednesday)])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        presenter.refreshSchedule(today: tuesday, calendar: calendar)
        presenter.selectedDay = .friday

        presenter.refreshSchedule(today: wednesday, calendar: calendar)

        #expect(presenter.selectedDay == .wednesday)
    }

    @Test func failedRefreshKeepsSelectionUntilARetrySucceeds() throws {
        let tuesday = try makeDate(day: 20)
        let wednesday = try makeDate(day: 21)
        let interactor = TestInteractor(scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: wednesday)])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        presenter.refreshSchedule(today: tuesday, calendar: calendar)
        presenter.selectedDay = .friday
        interactor.fetchError = "failed"

        presenter.refreshSchedule(today: wednesday, calendar: calendar)
        #expect(presenter.selectedDay == .friday)
        #expect(presenter.scheduleLoadError != nil)

        interactor.fetchError = nil
        presenter.refreshSchedule(today: wednesday, calendar: calendar)
        #expect(presenter.selectedDay == .wednesday)
        #expect(presenter.scheduleLoadError == nil)
    }

    @Test func refreshIfChangedReloadsOnceAndRetriesFailedReads() throws {
        let today = try makeDate(day: 25)
        let interactor = TestInteractor(scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: today)])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        presenter.ensureSchedule(today: today, calendar: calendar)
        #expect(interactor.fetchCount == 1)

        presenter.refreshIfChanged(today: today, calendar: calendar)
        #expect(interactor.fetchCount == 1)
        interactor.scheduleRevision += 1
        interactor.fetchError = "failed"
        presenter.refreshIfChanged(today: today, calendar: calendar)
        #expect(interactor.fetchCount == 2)
        #expect(presenter.scheduleLoadError != nil)

        interactor.fetchError = nil
        presenter.refreshIfChanged(today: today, calendar: calendar)
        #expect(interactor.fetchCount == 3)
        #expect(presenter.scheduleLoadError == nil)
        presenter.refreshIfChanged(today: today, calendar: calendar)
        #expect(interactor.fetchCount == 3)
    }

    @Test func ensureSchedule_preservesAnActivePlan() throws {
        let today = try makeDate(day: 25)
        let interactor = TestInteractor(
            scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: today)]
        )
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.endDayCalls.isEmpty)
        #expect(interactor.refreshCalls.isEmpty)
    }

    @Test func ensureSchedule_closesElapsedDayBeforeKeepingTodayPlan() throws {
        let yesterday = try makeDate(day: 24)
        let today = try makeDate(day: 25)
        let interactor = TestInteractor(
            scheduledTasks: [
                ScheduledTask(taskId: UUID(), scheduledDate: yesterday),
                ScheduledTask(taskId: UUID(), scheduledDate: today)
            ]
        )
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.endDayCalls == [yesterday])
        #expect(interactor.refreshCalls.isEmpty)
    }

    @Test func ensureSchedule_refreshesWhenThereIsNoActivePlan() throws {
        let today = try makeDate(day: 25)
        let interactor = TestInteractor()
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.endDayCalls.isEmpty)
        #expect(interactor.refreshCalls == [today])
    }

    @Test func ensureScheduleReportsFailure() throws {
        let today = try makeDate(day: 25)
        let interactor = TestInteractor()
        interactor.ensureError = CleaningScheduleCoordinatorError.pendingPersistenceChanges
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(router.messages.count == 1)
        #expect(interactor.refreshCalls.isEmpty)
        #expect(interactor.endDayCalls.isEmpty)
    }

    @Test func ensureSchedule_refreshesWhenOnlyNextWeekIsPlanned() throws {
        let today = try makeDate(day: 19)
        let nextMonday = try makeDate(day: 26)
        let interactor = TestInteractor(scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: nextMonday)])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.refreshCalls == [today])
    }

    @Test func ensureSchedule_keepsSundayPlanIncludingLateInTheDay() throws {
        let today = try makeDate(day: 19)
        let sundayEvening = try #require(calendar.date(byAdding: .hour, value: 23, to: makeDate(day: 25)))
        let nextMonday = try makeDate(day: 26)
        let interactor = TestInteractor(scheduledTasks: [
            ScheduledTask(taskId: UUID(), scheduledDate: sundayEvening),
            ScheduledTask(taskId: UUID(), scheduledDate: nextMonday)
        ])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.refreshCalls.isEmpty)
    }

    @Test func ensureSchedule_rollsOverWhenOnlyFutureWeekIsPlanned() throws {
        let today = try makeDate(day: 25)
        let yesterday = try makeDate(day: 24)
        let nextMonday = try makeDate(day: 26)
        let interactor = TestInteractor(scheduledTasks: [
            ScheduledTask(taskId: UUID(), scheduledDate: yesterday),
            ScheduledTask(taskId: UUID(), scheduledDate: nextMonday)
        ])
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.endDayCalls == [yesterday])
        #expect(interactor.refreshCalls.isEmpty)
    }

    @Test func ensureSchedule_usesLocalWeekBoundaryAcrossDaylightSavingTime() throws {
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let sunday = try #require(localCalendar.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        let monday = try #require(localCalendar.date(byAdding: .day, value: 1, to: sunday))
        let interactor = TestInteractor(scheduledTasks: [ScheduledTask(taskId: UUID(), scheduledDate: monday)])
        interactor.schedulerCalendar = localCalendar
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: sunday, calendar: localCalendar)

        #expect(interactor.refreshCalls == [sunday])
    }

    @Test func ensureSchedule_generatesCurrentWeekWithoutDuplicatingMovedOccurrence() throws {
        let today = try makeDate(day: 19)
        let room = Room(name: "Kitchen", kind: .kitchen, createdAt: today)
        let daily = RoomTask(name: "Daily", roomId: room.id, frequency: .daily,
                             estimatedDuration: .fifteenMinutes, createdAt: today)
        let yearly = RoomTask(name: "Yearly", roomId: room.id, frequency: .yearly,
                              estimatedDuration: .fifteenMinutes, createdAt: today)
        let original = ScheduledTask(taskId: yearly.id, scheduledDate: today, status: .postponed)
        let movedDate = try #require(calendar.date(byAdding: .day, value: 14, to: today))
        let moved = ScheduledTask(taskId: yearly.id, scheduledDate: movedDate, sourceOccurrenceId: original.id)
        let interactor = TestInteractor(scheduledTasks: [original, moved])
        interactor.rooms = [room]
        interactor.roomTasks = [daily, yearly]
        interactor.schedulerCalendar = calendar
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)
        let firstResult = interactor.scheduledTasks
        presenter.ensureSchedule(today: today, calendar: calendar)

        #expect(interactor.refreshCalls == [today])
        #expect(firstResult.filter { $0.taskId == daily.id && $0.status == .planned }.count == 7)
        #expect(firstResult.filter { $0.taskId == yearly.id && $0.status == .planned } == [moved])
        #expect(interactor.scheduledTasks == firstResult)
        #expect(presenter.tasks(for: .monday).contains { $0.name == daily.name })
    }

    @Test(arguments: [
        (Frequency.daily, 6),
        (.timesPerWeek(1), 0),
        (.everyXDays(3), 2),
        (.yearly, 0)
    ])
    func movedOccurrenceIsNotRecreated(frequency: Frequency, expectedCount: Int) throws {
        let today = try makeDate(day: 19)
        let room = Room(name: "Kitchen", kind: .kitchen, createdAt: today)
        let task = RoomTask(name: "Task", roomId: room.id, frequency: frequency,
                            estimatedDuration: .fifteenMinutes, createdAt: today)
        let original = ScheduledTask(taskId: task.id, scheduledDate: today, status: .postponed)
        let movedDate = try #require(calendar.date(byAdding: .day, value: 14, to: today))
        let moved = ScheduledTask(taskId: task.id, scheduledDate: movedDate, sourceOccurrenceId: original.id)
        let interactor = TestInteractor(scheduledTasks: [original, moved])
        interactor.rooms = [room]
        interactor.roomTasks = [task]
        interactor.schedulerCalendar = calendar
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.ensureSchedule(today: today, calendar: calendar)
        let firstResult = interactor.scheduledTasks
        presenter.ensureSchedule(today: today, calendar: calendar)

        let currentWeek = firstResult.filter { $0.status == .planned && $0.scheduledDate < movedDate }
        #expect(currentWeek.count == expectedCount)
        #expect(!currentWeek.contains { calendar.isDate($0.scheduledDate, inSameDayAs: today) })
        #expect(firstResult.contains(moved))
        #expect(interactor.scheduledTasks == firstResult)
    }

    @Test(arguments: [Frequency.daily, .timesPerWeek(1), .everyXDays(3), .yearly])
    func twiceMovedOccurrenceDoesNotReturnOnLatestSourceDay(frequency: Frequency) throws {
        let today = try makeDate(day: 26)
        let previousWeek = try makeDate(day: 19)
        let task = RoomTask(name: "Task", roomId: UUID(), frequency: frequency,
                            estimatedDuration: .fifteenMinutes, createdAt: previousWeek)
        let original = ScheduledTask(taskId: task.id, scheduledDate: previousWeek, status: .postponed)
        let second = ScheduledTask(taskId: task.id, scheduledDate: today, originalScheduledDate: previousWeek,
                                   status: .postponed, sourceOccurrenceId: original.id)
        let movedDate = try #require(calendar.date(byAdding: .day, value: 14, to: today))
        let moved = ScheduledTask(taskId: task.id, scheduledDate: movedDate, originalScheduledDate: previousWeek,
                                  sourceOccurrenceId: second.id)
        let input = SchedulingInput(tasks: [task], scheduledTasks: [original, second, moved], completedTasks: [],
                                    skippedTasks: [], today: today, dailyLimit: 30, calendar: calendar)

        let mutation = SchedulingService().makeMutation(input: input)

        #expect(!mutation.occurrencesToCreate.contains { calendar.isDate($0.scheduledDate, inSameDayAs: today) })
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    @Test func weekdayName_usesProvidedCalendarLocale() {
        var polishCalendar = Calendar(identifier: .gregorian)
        polishCalendar.locale = Locale(identifier: "pl")

        #expect(ScheduleWeekday.monday.localizedName(in: polishCalendar) == "Poniedziałek")
        #expect(ScheduleWeekday.thursday.localizedShortName(in: polishCalendar) == "Czw.")
    }

    @Test func skipFailureShowsErrorWithoutRefreshing() {
        let interactor = TestInteractor()
        interactor.skipError = CleaningScheduleCoordinatorError.pendingPersistenceChanges
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)
        let row = ScheduleTaskRow(id: UUID(), name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: .planned)

        presenter.skip(row)

        #expect(router.messages.count == 1)
        #expect(interactor.fetchCount == 0)
    }

    @Test func undoSkipWithMissingHistoryShowsAnError() {
        let interactor = TestInteractor()
        interactor.undoSkipError = CleaningScheduleCoordinatorError.skippedTaskHistoryNotFound
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)
        let row = ScheduleTaskRow(id: UUID(), name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: .skipped)

        presenter.undoSkip(row)

        #expect(router.messages.count == 1)
        #expect(interactor.fetchCount == 0)
    }

    @Test func undoSkipWithHandledSuccessorShowsAnError() {
        let interactor = TestInteractor()
        interactor.undoSkipError = CleaningScheduleCoordinatorError.skipSuccessorAlreadyHandled
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)
        let row = ScheduleTaskRow(id: UUID(), name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: .skipped)

        presenter.undoSkip(row)

        #expect(router.messages.count == 1)
        #expect(interactor.fetchCount == 0)
    }

    @Test(arguments: [CleaningScheduleCoordinatorError.rescheduleDateInPast,
                      .rescheduleDuplicateTask, .rescheduleDailyLimitExceeded, .roomTaskNotFound])
    func rejectedRescheduleReturnsMessageWithoutFetching(error: CleaningScheduleCoordinatorError) {
        let interactor = TestInteractor()
        interactor.rescheduleError = error
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        let row = ScheduleTaskRow(id: UUID(), name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: .planned)

        let message = presenter.reschedule(row, for: Date())

        #expect(message?.isEmpty == false)
        #expect(interactor.fetchCount == 0)
    }

    @Test func successfulRescheduleRefreshesSchedule() {
        let interactor = TestInteractor()
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        let row = ScheduleTaskRow(id: UUID(), name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: .planned)

        #expect(presenter.reschedule(row, for: Date()) == nil)
        #expect(interactor.fetchCount == 1)
    }

    @Test func rescheduleActionPresentsSelectedTaskAndWaitsForSave() throws {
        let interactor = TestInteractor()
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)
        let row = ScheduleTaskRow(id: UUID(), name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: .planned)

        presenter.onRescheduleTaskTapped(row)

        #expect(router.taskToReschedule == row)
        #expect(interactor.actions.isEmpty)

        let save = try #require(router.onReschedule)
        let message = save(try makeDate(day: 21))

        #expect(message == nil)
        #expect(interactor.actions == ["reschedule"])
        #expect(interactor.fetchCount == 1)
    }

    @Test func scheduledCarriedQuotaDoesNotShowItsBacklogMarkerAsAnExtraTask() throws {
        let today = try makeDate(day: 26)
        let nextMonth = try #require(calendar.date(byAdding: .day, value: 6, to: today))
        let originalDay = try makeDate(day: 31)
        let room = Room(name: "Kitchen", kind: .kitchen, createdAt: today)
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .monthly,
                            estimatedDuration: .fifteenMinutes, createdAt: today)
        let backlog = ScheduledTask(taskId: task.id, scheduledDate: nextMonth,
                                    originalScheduledDate: originalDay, status: .postponed)
        let planned = ScheduledTask(taskId: task.id, scheduledDate: nextMonth,
                                    originalScheduledDate: originalDay, sourceOccurrenceId: backlog.id)
        let interactor = TestInteractor(scheduledTasks: [backlog, planned])
        interactor.rooms = [room]
        interactor.roomTasks = [task]
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.fetchSchedule(today: today, calendar: calendar)

        #expect(presenter.tasks(for: .sunday).map(\.id) == [planned.id])

        let pendingInteractor = TestInteractor(scheduledTasks: [backlog])
        pendingInteractor.rooms = [room]
        pendingInteractor.roomTasks = [task]
        let pendingPresenter = SchedulePresenter(interactor: pendingInteractor, router: TestRouter())
        pendingPresenter.fetchSchedule(today: today, calendar: calendar)
        #expect(pendingPresenter.tasks(for: .sunday).first?.isBacklog == true)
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

private extension SchedulePresenterTests {
    // MARK: - Test Doubles

    private final class TestInteractor: ScheduleInteractor {
        var scheduleRevision = 0
        private(set) var scheduledTasks: [ScheduledTask]
        var rooms: [Room] = []
        var roomTasks: [RoomTask] = []
        var completions: [CompletedTask] = []
        var schedulerCalendar: Calendar?
        private(set) var endDayCalls: [Date] = []
        private(set) var refreshCalls: [Date] = []
        var skipError: Error?
        var undoSkipError: Error?
        var rescheduleError: Error?
        var undoRescheduleError: Error?
        var ensureError: Error?
        var fetchError: String?
        var actionError: Error?
        private(set) var actions: [String] = []
        private(set) var fetchCount = 0

        func ensureScheduleCurrent(today: Date) throws {
            if let ensureError { throw ensureError }
            var fallback = Calendar(identifier: .gregorian)
            fallback.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let calendar = schedulerCalendar ?? fallback
            let action = try SchedulingFreshnessPlanner().action(
                today: today, occurrences: scheduledTasks, calendar: calendar
            )
            switch action {
            case .none:
                break
            case .refresh:
                _ = try refreshSchedule(today: today, dailyLimit: dailyScheduleLimit())
            case let .endDay(yesterday):
                _ = try endScheduleDay(endedAt: yesterday, dailyLimit: dailyScheduleLimit())
            }
        }

        init(scheduledTasks: [ScheduledTask] = []) {
            self.scheduledTasks = scheduledTasks
        }

        func fetchScheduleSnapshot(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot {
            fetchCount += 1
            if fetchError != nil { throw CleaningScheduleCoordinatorError.pendingPersistenceChanges }
            return try ScheduleReadService.makeSnapshot(input: ScheduleReadService.Input(
                today: today, calendar: calendar, rooms: rooms, tasks: roomTasks,
                occurrences: scheduledTasks, completions: completions
            ))
        }

        func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws {
            actions.append("complete")
            if let actionError { throw actionError }
        }

        func undoCompletion(
            id: UUID,
            historyOnlyCompletionID: UUID?,
            undoneAt: Date,
            dailyLimit: Int
        ) throws {
            actions.append(historyOnlyCompletionID == nil ? "uncomplete" : "history")
            if let actionError { throw actionError }
        }

        func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            actions.append("skip")
            if let skipError { throw skipError }
            if let actionError { throw actionError }
            return ScheduleMutation()
        }

        func rescheduleScheduledTask(
            id: UUID,
            for scheduledDate: Date,
            rescheduledAt: Date
        ) throws {
            actions.append("reschedule")
            if let rescheduleError { throw rescheduleError }
            if let actionError { throw actionError }
        }

        func undoRescheduleScheduledTask(id: UUID, restoredAt: Date) throws {
            actions.append("undoReschedule")
            if let undoRescheduleError { throw undoRescheduleError }
            if let actionError { throw actionError }
        }

        func undoSkipScheduledTask(id: UUID, restoredAt: Date) throws {
            actions.append("undoSkip")
            if let undoSkipError { throw undoSkipError }
            if let actionError { throw actionError }
        }

        func endScheduleDay(endedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            endDayCalls.append(endedAt)
            return ScheduleMutation()
        }

        func refreshSchedule(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
            refreshCalls.append(today)
            guard let schedulerCalendar else { return ScheduleMutation() }
            let mutation = SchedulingService().makeMutation(input: SchedulingInput(
                tasks: roomTasks, scheduledTasks: scheduledTasks, completedTasks: [], skippedTasks: [],
                today: today, dailyLimit: dailyLimit, calendar: schedulerCalendar
            ))
            for occurrence in mutation.occurrencesToUpdate {
                if let index = scheduledTasks.firstIndex(where: { $0.id == occurrence.id }) {
                    scheduledTasks[index] = occurrence
                }
            }
            scheduledTasks.append(contentsOf: mutation.occurrencesToCreate)
            return mutation
        }

        func dailyScheduleLimit() -> Int {
            30
        }
    }

    private final class TestRouter: ScheduleRouter {
        private(set) var messages: [String] = []
        private(set) var taskToReschedule: ScheduleTaskRow?
        private(set) var onReschedule: ((Date) -> String?)?

        func showError(message: String) { messages.append(message) }

        func presentScheduleTaskRescheduleSheet(task: ScheduleTaskRow, onReschedule: @escaping (Date) -> String?) {
            taskToReschedule = task
            self.onReschedule = onReschedule
        }
    }
}

private extension SchedulePresenterTests {
    @Test func scheduleUsesRoomCustomIconsForOccurrencesAndHistory() throws {
        let today = try makeDate(day: 19)
        let custom = Room(name: "Studio", kind: .customRoom, isCustom: true, customIcon: "paintbrush", createdAt: today)
        let standard = Room(name: "Kitchen", kind: .kitchen, createdAt: today)
        let customTask = RoomTask(name: "Clean studio", roomId: custom.id, frequency: .weekly,
                                  estimatedDuration: .fifteenMinutes, createdAt: today)
        let standardTask = RoomTask(name: "Clean kitchen", roomId: standard.id, frequency: .weekly,
                                    estimatedDuration: .fifteenMinutes, createdAt: today)
        let customPlan = ScheduledTask(taskId: customTask.id, scheduledDate: today)
        let standardPlan = ScheduledTask(taskId: standardTask.id, scheduledDate: today)
        let customHistory = CompletedTask(taskId: customTask.id, completedAt: today)
        let standardHistory = CompletedTask(taskId: standardTask.id, completedAt: today)
        let interactor = TestInteractor(scheduledTasks: [customPlan, standardPlan])
        interactor.rooms = [custom, standard]
        interactor.roomTasks = [customTask, standardTask]
        interactor.completions = [customHistory, standardHistory]
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.fetchSchedule(today: today, calendar: calendar)

        let rows = presenter.tasks(for: .monday)
        #expect(rows.first { $0.id == customPlan.id }?.symbolName == "paintbrush")
        #expect(rows.first { $0.id == customHistory.id }?.symbolName == "paintbrush")
        #expect(rows.first { $0.id == standardPlan.id }?.symbolName == standard.kind.symbolName)
        #expect(rows.first { $0.id == standardHistory.id }?.symbolName == standard.kind.symbolName)
    }

    @Test(arguments: ["rooms", "tasks", "scheduled", "completed"])
    func failedFetchShowsRetryableStateAndKeepsLastSnapshot(fetch: String) throws {
        let today = try makeDate(day: 19)
        let room = Room(name: "Kitchen", kind: .kitchen, createdAt: today)
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .weekly,
                            estimatedDuration: .fifteenMinutes, createdAt: today)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: today)
        let interactor = TestInteractor(scheduledTasks: [occurrence])
        interactor.rooms = [room]
        interactor.roomTasks = [task]
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        presenter.ensureSchedule(today: today, calendar: calendar)
        #expect(presenter.tasks(for: .monday).map(\.id) == [occurrence.id])

        interactor.fetchError = fetch
        presenter.ensureSchedule(today: today, calendar: calendar)
        #expect(presenter.scheduleLoadError != nil)
        #expect(presenter.tasks(for: .monday).map(\.id) == [occurrence.id])

        interactor.fetchError = nil
        presenter.ensureSchedule(today: today, calendar: calendar)
        #expect(presenter.scheduleLoadError == nil)
        #expect(presenter.tasks(for: .monday).map(\.id) == [occurrence.id])
    }

    @Test(arguments: ["complete", "uncomplete", "history", "skip", "reschedule", "undoReschedule", "undoSkip"])
    func savedActionWithFailedReloadShowsSavedMessage(action: String) {
        let interactor = TestInteractor()
        interactor.fetchError = "rooms"
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)
        let rescheduleError = perform(action: action, presenter: presenter)

        #expect(interactor.actions == [action])
        #expect(rescheduleError == nil)
        #expect(presenter.scheduleLoadError == String(localized: .init(
            "schedule.error.saved_refresh_failed",
            defaultValue: "Your change was saved, but the schedule could not be refreshed. Please try again."
        )))
        #expect(router.messages.isEmpty)

        interactor.fetchError = nil
        presenter.ensureSchedule(today: Date())
        #expect(presenter.scheduleLoadError == nil)
        #expect(interactor.actions == [action])
    }

    @Test(arguments: ["complete", "uncomplete", "history", "skip", "reschedule", "undoReschedule", "undoSkip"])
    func failedActionReportsFailureWithoutReload(action: String) {
        let interactor = TestInteractor()
        interactor.actionError = CleaningScheduleCoordinatorError.pendingPersistenceChanges
        let router = TestRouter()
        let presenter = SchedulePresenter(interactor: interactor, router: router)
        let rescheduleError = perform(action: action, presenter: presenter)

        #expect(interactor.actions == [action])
        #expect(interactor.fetchCount == 0)
        #expect(presenter.scheduleLoadError == nil)
        if action == "reschedule" {
            #expect(rescheduleError?.isEmpty == false)
            #expect(router.messages.isEmpty)
        } else {
            #expect(router.messages.count == 1)
        }
    }

    @discardableResult
    func perform(action: String, presenter: SchedulePresenter) -> String? {
        let statuses: [String: ScheduledTaskStatus] = [
            "uncomplete": .completed,
            "history": .completed,
            "undoReschedule": .postponed,
            "undoSkip": .skipped
        ]
        let status = statuses[action] ?? .planned
        let rowID = UUID()
        let row = ScheduleTaskRow(id: rowID, name: "Task", roomName: "Kitchen", duration: 15,
                                  symbolName: "house", status: status, canUndoReschedule: true,
                                  historyOnlyCompletionID: action == "history" ? rowID : nil)
        switch action {
        case "complete": presenter.complete(row)
        case "uncomplete", "history": presenter.uncomplete(row)
        case "skip": presenter.skip(row)
        case "reschedule": return presenter.reschedule(row, for: Date())
        case "undoReschedule": presenter.undoReschedule(row)
        case "undoSkip": presenter.undoSkip(row)
        default: Issue.record("Unknown action")
        }
        return nil
    }

    @Test func scheduleDistinguishesActiveBacklogFromHistoryAndCancelledReplacements() throws {
        let monday = try makeDate(day: 19)
        let tuesday = try makeDate(day: 20)
        let wednesday = try makeDate(day: 21)
        let room = Room(name: "Kitchen", kind: .kitchen, createdAt: monday)
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .weekly,
                            estimatedDuration: .fifteenMinutes, createdAt: monday)
        let moved = ScheduledTask(taskId: task.id, scheduledDate: monday, status: .postponed)
        let planned = ScheduledTask(taskId: task.id, scheduledDate: tuesday, sourceOccurrenceId: moved.id)
        let backlog = ScheduledTask(taskId: task.id, scheduledDate: monday, status: .postponed)
        let restored = ScheduledTask(taskId: task.id, scheduledDate: monday)
        let cancelled = ScheduledTask(taskId: task.id, scheduledDate: wednesday, status: .cancelled,
                                      sourceOccurrenceId: restored.id)
        let interactor = TestInteractor(scheduledTasks: [moved, planned, backlog, restored, cancelled])
        interactor.rooms = [room]
        interactor.roomTasks = [task]
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())

        presenter.fetchSchedule(today: monday, calendar: calendar)

        let mondayRows = presenter.tasks(for: .monday)
        let movedRow = try #require(mondayRows.first { $0.id == moved.id })
        let backlogRow = try #require(mondayRows.first { $0.id == backlog.id })
        #expect(!movedRow.isBacklog)
        #expect(movedRow.canUndoReschedule)
        #expect(backlogRow.isBacklog)
        #expect(!backlogRow.canUndoReschedule)
        #expect(movedRow.statusDescription != backlogRow.statusDescription)
        #expect(mondayRows.contains { $0.id == restored.id && $0.status == .planned })
        #expect(presenter.tasks(for: .tuesday).contains { $0.id == planned.id })
        #expect(!presenter.tasks(for: .wednesday).contains { $0.id == cancelled.id })
    }
}
