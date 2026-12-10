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

    // MARK: - Test Doubles

    private final class TestInteractor: ScheduleInteractor {
        private let scheduledTasks: [ScheduledTask]
        private(set) var endDayCalls: [Date] = []
        private(set) var refreshCalls: [Date] = []
        var skipError: Error?
        var undoSkipError: Error?
        private(set) var fetchCount = 0

        init(scheduledTasks: [ScheduledTask] = []) {
            self.scheduledTasks = scheduledTasks
        }

        func fetchAllRooms() throws -> [Room] {
            []
        }

        func fetchAllRoomTasks() throws -> [RoomTask] {
            []
        }

        func fetchAllScheduledTasks() throws -> [ScheduledTask] {
            fetchCount += 1
            return scheduledTasks
        }

        func fetchAllCompletedTasks() throws -> [CompletedTask] { [] }

        func deleteHistoryOnlyCompletion(id: UUID) throws {}

        func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
            SchedulingOccurrenceAnalyzer().backlogOccurrences(in: scheduledTasks)
        }

        func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws {}

        func uncompleteScheduledTask(
            id: UUID,
            uncompletedAt: Date,
            dailyLimit: Int
        ) throws -> ScheduleMutation {
            ScheduleMutation()
        }

        func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            if let skipError { throw skipError }
            return ScheduleMutation()
        }

        func rescheduleScheduledTask(
            id: UUID,
            for scheduledDate: Date,
            rescheduledAt: Date
        ) throws {}

        func undoRescheduleScheduledTask(id: UUID, restoredAt: Date) throws {}

        func undoSkipScheduledTask(id: UUID, restoredAt: Date) throws {
            if let undoSkipError { throw undoSkipError }
        }

        func endScheduleDay(endedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            endDayCalls.append(endedAt)
            return ScheduleMutation()
        }

        func refreshSchedule(today: Date, dailyLimit: Int) throws -> ScheduleMutation {
            refreshCalls.append(today)
            return ScheduleMutation()
        }

        func dailyScheduleLimit() -> Int {
            30
        }
    }

    private final class TestRouter: ScheduleRouter {
        private(set) var messages: [String] = []
        func showError(message: String) { messages.append(message) }
    }
}
