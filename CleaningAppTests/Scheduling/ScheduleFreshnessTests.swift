import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - ScheduleFreshnessTests

@Suite(.tags(.home, .critical))
@MainActor
struct ScheduleFreshnessTests {
    @Test func freshnessPolicyHandlesCurrentWeekAndElapsedDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)))
        let sunday = try #require(calendar.date(byAdding: .day, value: 6, to: monday))
        let sundayEvening = try #require(calendar.date(byAdding: .hour, value: 23, to: sunday))
        let nextMonday = try #require(calendar.date(byAdding: .day, value: 7, to: monday))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: monday))
        let yesterdayEvening = try #require(calendar.date(byAdding: .hour, value: 18, to: yesterday))
        let planner = SchedulingFreshnessPlanner()

        #expect(try planner.action(today: monday, occurrences: [], calendar: calendar) == .refresh)
        #expect(try planner.action(today: monday, occurrences: [
            ScheduledTask(taskId: UUID(), scheduledDate: nextMonday)
        ], calendar: calendar) == .refresh)
        #expect(try planner.action(today: monday, occurrences: [
            ScheduledTask(taskId: UUID(), scheduledDate: sundayEvening)
        ], calendar: calendar) == .none)
        #expect(try planner.action(today: monday, occurrences: [
            ScheduledTask(taskId: UUID(), scheduledDate: yesterdayEvening),
            ScheduledTask(taskId: UUID(), scheduledDate: sundayEvening)
        ], calendar: calendar) == .endDay(yesterday))
    }

    @Test func rolloverUsesLocalCalendarAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let sunday = try #require(calendar.date(byAdding: .day, value: -1, to: monday))
        let lateSunday = try #require(calendar.date(byAdding: .hour, value: 22, to: sunday))
        let occurrence = ScheduledTask(taskId: UUID(), scheduledDate: lateSunday)

        let action = try SchedulingFreshnessPlanner().action(
            today: monday, occurrences: [occurrence], calendar: calendar
        )

        #expect(action == .endDay(sunday))
    }

    @Test func freshStartOfferRequiresTwoWeeksAwayAndMissedWorkEvenAfterRollover() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let lastActive = try fixture.date(6)
        let recent = try fixture.date(7)
        let missed = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(19))
        #expect(try !fixture.coordinator.shouldOfferFreshStart(lastActiveAt: lastActive, today: today, dailyLimit: 30))
        try fixture.scheduled.save(missed)
        #expect(try !fixture.coordinator.shouldOfferFreshStart(lastActiveAt: nil, today: today, dailyLimit: 30))
        #expect(try !fixture.coordinator.shouldOfferFreshStart(lastActiveAt: recent, today: today, dailyLimit: 30))
        #expect(try fixture.coordinator.shouldOfferFreshStart(lastActiveAt: lastActive, today: today, dailyLimit: 30))

        try fixture.coordinator.ensureCurrent(today: today, dailyLimit: 30)

        #expect(try fixture.coordinator.shouldOfferFreshStart(lastActiveAt: lastActive, today: today, dailyLimit: 30))
    }

    #if DEV || MOCK
    @Test func simulatedAbsenceCreatesMissedWorkAndCanBeRepeatedAfterEitherChoice() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(26)
        let yesterday = try fixture.date(25)
        let completion = CompletedTask(taskId: fixture.task.id, completedAt: yesterday)
        try fixture.completed.save(completion)

        let lastActiveAt = try fixture.coordinator.simulateAbsence(today: today, dailyLimit: 30)
        let seeded = try #require(try fixture.scheduled.fetchAll().first)
        #expect(lastActiveAt == (try fixture.date(5)))
        #expect(seeded.scheduledDate == (try fixture.date(24)))
        try fixture.coordinator.ensureCurrent(today: today, dailyLimit: 30)
        #expect(try fixture.coordinator.shouldOfferFreshStart(lastActiveAt: lastActiveAt, today: today, dailyLimit: 30))

        // Keeping the current plan lets the next simulation reuse the existing carryover.
        let beforeRepeat = try fixture.scheduled.fetchAll()
        #expect(try fixture.coordinator.simulateAbsence(today: today, dailyLimit: 30) == lastActiveAt)
        #expect(try fixture.scheduled.fetchAll() == beforeRepeat)

        let freshPlan = try fixture.coordinator.makeFreshStartMutation(today: today, dailyLimit: 30)
        try fixture.scheduled.apply(freshPlan)
        #expect(try fixture.scheduled.fetchSingle(for: seeded.id)?.status == .cancelled)
        #expect(try fixture.coordinator.simulateAbsence(today: today, dailyLimit: 30) == lastActiveAt)
        #expect(try fixture.coordinator.shouldOfferFreshStart(lastActiveAt: lastActiveAt, today: today, dailyLimit: 30))
        #expect(try fixture.completed.fetchAll().map(\.id) == [completion.id])
    }
    #endif

    @Test(arguments: [false, true])
    func homeOpeningRollsOverAndRepeatedRefreshIsStable(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let yesterday = try fixture.date(19)
        let today = try fixture.date(20)
        let lateYesterday = try #require(fixture.calendar.date(byAdding: .hour, value: 18, to: yesterday))
        let stale = ScheduledTask(taskId: fixture.task.id, scheduledDate: lateYesterday)
        let preserved = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(22))
        try fixture.scheduled.save(stale)
        try fixture.scheduled.save(preserved)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router)

        presenter.refreshToday(today: today)

        #expect(try fixture.scheduled.fetchSingle(for: stale.id)?.status == .postponed)
        #expect(try fixture.scheduled.fetchSingle(for: preserved.id)?.status == .planned)
        let first = try fixture.scheduled.fetchAll()
        #expect(first.contains { $0.sourceOccurrenceId == stale.id && $0.status == .planned })
        presenter.refreshToday(today: today)
        let second = try fixture.scheduled.fetchAll()
        #expect(Set(first.map(\.id)) == Set(second.map(\.id)))
        #expect(router.messages.isEmpty)
    }

    @Test func homeShowsOnlyTodaysTasksAndRefreshesWhenTheDayChanges() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let tomorrow = try fixture.date(21)
        let afternoon = try #require(fixture.calendar.date(byAdding: .hour, value: 15, to: today))
        let todaysTask = ScheduledTask(taskId: fixture.task.id, scheduledDate: afternoon)
        let tomorrowsTask = ScheduledTask(taskId: fixture.task.id, scheduledDate: tomorrow)
        try fixture.scheduled.save(todaysTask)
        try fixture.scheduled.save(tomorrowsTask)
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: HomeTestRouter(), calendar: fixture.calendar
        )

        presenter.refreshToday(today: today)

        #expect(presenter.todayScheduledTaskRows.map(\.id) == [todaysTask.id])
        #expect(presenter.todayScheduledTaskRows.first?.roomName == "Kitchen")
        #expect(presenter.todayEstimatedMinutes == 15)

        presenter.refreshIfScheduleChanged(today: tomorrow)

        #expect(presenter.today == tomorrow)
        #expect(presenter.todayScheduledTaskRows.map(\.id) == [tomorrowsTask.id])
    }

    @Test(arguments: [false, true])
    func homeCompletionPersistsAndUpdatesDailyProgress(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let today = try fixture.date(20)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(occurrence)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        presenter.refreshToday(today: today)
        let planned = try #require(presenter.todayScheduledTaskRows.first)
        #expect(presenter.completedTaskCount == 0)
        let completedAt = try #require(fixture.calendar.date(byAdding: .hour, value: 10, to: today))

        presenter.onCompletionToggled(planned, at: completedAt)

        let completed = try #require(presenter.todayScheduledTaskRows.first)
        #expect(completed.id == occurrence.id)
        #expect(completed.isCompleted)
        #expect(presenter.emptyState == nil)
        #expect(presenter.completedTaskCount == 1)
        #expect(presenter.completionCelebrationTrigger == 1)
        #expect(presenter.gamificationStats?.currentStreak == 1)
        #expect(presenter.gamificationStats?.tasksThisWeek == 1)
        #expect(presenter.gamificationStats?.activityData[today] == 1)
        #expect(presenter.todayScheduledTaskRows.count == 1)
        #expect(presenter.todayEstimatedMinutes == 15)
        let history = try fixture.completed.fetchAll(linkedTo: occurrence.id)
        #expect(history.map(\.completedAt) == [completedAt])

        let reloaded = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        reloaded.refreshToday(today: today)
        #expect(reloaded.todayScheduledTaskRows == [completed])
        #expect(reloaded.completionCelebrationTrigger == 0)
        reloaded.onCompletionToggled(completed, at: completedAt)

        #expect(reloaded.todayScheduledTaskRows == [planned])
        #expect(reloaded.completedTaskCount == 0)
        #expect(reloaded.completionCelebrationTrigger == 0)
        #expect(reloaded.gamificationStats?.currentStreak == 0)
        #expect(reloaded.gamificationStats?.tasksThisWeek == 0)
        #expect(reloaded.gamificationStats?.activityData[today] == 0)
        #expect(try fixture.completed.fetchAll(linkedTo: occurrence.id).isEmpty)
        #expect(router.messages.isEmpty)
    }

    @Test func homeShowsNextPlannedTaskAndRemainingWork() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let otherTask = RoomTask(name: "Quick task", roomId: fixture.task.roomId, frequency: .daily,
                                 estimatedDuration: .fiveMinutes, createdAt: fixture.task.createdAt)
        try fixture.tasks.save(otherTask)
        try fixture.scheduled.save(ScheduledTask(taskId: fixture.task.id, scheduledDate: today))
        try fixture.scheduled.save(ScheduledTask(taskId: otherTask.id, scheduledDate: today))
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: HomeTestRouter(), calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let first = try #require(presenter.nextTask)

        #expect(first == presenter.todayScheduledTaskRows.first { $0.status == .planned })
        #expect(presenter.remainingTaskCount == 2)
        #expect(presenter.otherRemainingTaskCount == 1)
        #expect(presenter.remainingMinutes == 20)

        presenter.onCompletionToggled(first, at: today)
        let next = try #require(presenter.nextTask)
        #expect(next.id != first.id)
        #expect(presenter.remainingTaskCount == 1)
        #expect(presenter.otherRemainingTaskCount == 0)
        #expect(presenter.remainingMinutes == next.duration)

        presenter.onCompletionToggled(next, at: today)
        #expect(presenter.nextTask == nil)
        #expect(presenter.remainingTaskCount == 0)
        #expect(presenter.otherRemainingTaskCount == 0)
        #expect(presenter.remainingMinutes == 0)
        #expect(presenter.todayEstimatedMinutes == 20)
    }

    @Test func homeOpensSchedule() throws {
        let fixture = try Fixture(useSwiftData: false)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: HomeTestInteractor(fixture: fixture), router: router)

        presenter.onViewScheduleTapped()

        #expect(router.scheduleRequests == 1)
    }

    @Test(arguments: [false, true])
    func reopeningHomeKeepsTodaysChecklistAndResumesBacklogTomorrow(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let yesterday = try fixture.date(24)
        let today = try fixture.date(25)
        let tomorrow = try fixture.date(26)
        let monthlyTask = RoomTask(name: "Monthly", roomId: fixture.task.roomId, frequency: .monthly,
                                   estimatedDuration: .fifteenMinutes, createdAt: today)
        let backlogTask = RoomTask(name: "Backlog", roomId: fixture.task.roomId, frequency: .daily,
                                   estimatedDuration: .fifteenMinutes, createdAt: yesterday)
        try fixture.tasks.save(monthlyTask)
        try fixture.tasks.save(backlogTask)
        let daily = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        let monthly = ScheduledTask(taskId: monthlyTask.id, scheduledDate: today)
        let backlog = ScheduledTask(taskId: backlogTask.id, scheduledDate: yesterday, status: .postponed)
        try fixture.scheduled.save(daily)
        try fixture.scheduled.save(monthly)
        try fixture.scheduled.save(backlog)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        presenter.refreshToday(today: today)
        let dailyRow = try #require(presenter.todayScheduledTaskRows.first { $0.id == daily.id })
        presenter.onCompletionToggled(dailyRow, at: today)

        let reopened = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        reopened.refreshToday(today: today)
        #expect(Set(reopened.todayScheduledTaskRows.map(\.id)) == [daily.id, monthly.id])
        let monthlyRow = try #require(reopened.todayScheduledTaskRows.first { $0.id == monthly.id })
        reopened.onCompletionToggled(monthlyRow, at: today)
        #expect(reopened.completionCelebrationTrigger == 1)

        let finished = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        finished.refreshToday(today: today)
        #expect(Set(finished.todayScheduledTaskRows.map(\.id)) == [daily.id, monthly.id])
        #expect(finished.completedTaskCount == 2)
        #expect(try fixture.scheduled.fetchSuccessors(for: backlog.id).isEmpty)

        finished.refreshToday(today: tomorrow)
        let successor = try #require(try fixture.scheduled.fetchSuccessors(for: backlog.id).first)
        #expect(successor.scheduledDate == tomorrow)
        #expect(finished.todayScheduledTaskRows.contains { $0.id == successor.id })
        #expect(router.messages.isEmpty)
    }

    @Test func homeCelebratesOnlyTheFinalCheckmark() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let otherTask = RoomTask(name: "Other task", roomId: fixture.task.roomId, frequency: .daily,
                                 estimatedDuration: .fifteenMinutes, createdAt: fixture.task.createdAt)
        try fixture.tasks.save(otherTask)
        try fixture.scheduled.save(ScheduledTask(taskId: fixture.task.id, scheduledDate: today))
        try fixture.scheduled.save(ScheduledTask(taskId: otherTask.id, scheduledDate: today))
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: HomeTestRouter(), calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let first = try #require(presenter.todayScheduledTaskRows.first)

        presenter.onCompletionToggled(first, at: today)

        #expect(presenter.completedTaskCount == 1)
        #expect(presenter.completionCelebrationTrigger == 0)
        let last = try #require(presenter.todayScheduledTaskRows.first { !$0.isCompleted })

        presenter.onCompletionToggled(last, at: today)

        #expect(presenter.completedTaskCount == 2)
        #expect(presenter.completionCelebrationTrigger == 1)

        let completed = try #require(presenter.todayScheduledTaskRows.first { $0.id == last.id })
        presenter.onCompletionToggled(completed, at: today)
        presenter.onMoveToTomorrowTapped(last, at: today)

        #expect(presenter.todayScheduledTaskRows.count == 1)
        #expect(presenter.completedTaskCount == 1)
        #expect(presenter.completionCelebrationTrigger == 1)
    }

    @Test(arguments: [false, true])
    func homeMovesTaskToTomorrowAcrossTheWeekBoundary(useSwiftData: Bool) throws {
        let timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let fixture = try Fixture(useSwiftData: useSwiftData, timeZone: timeZone)
        let sunday = try fixture.date(25)
        let monday = try fixture.date(26)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: sunday)
        let saturday = try fixture.date(24)
        let backlogTask = RoomTask(name: "Backlog", roomId: fixture.task.roomId, frequency: .daily,
                                   estimatedDuration: .fifteenMinutes, createdAt: saturday)
        let backlog = ScheduledTask(taskId: backlogTask.id, scheduledDate: saturday, status: .postponed)
        try fixture.tasks.save(backlogTask)
        try fixture.scheduled.save(occurrence)
        try fixture.scheduled.save(backlog)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: router, calendar: fixture.calendar
        )
        presenter.refreshToday(today: sunday)
        let row = try #require(presenter.todayScheduledTaskRows.first)

        presenter.onMoveToTomorrowTapped(row, at: sunday)

        #expect(presenter.todayScheduledTaskRows.isEmpty)
        #expect(presenter.emptyState == .restDay)
        #expect(presenter.todayEstimatedMinutes == 0)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .postponed)
        let successors = try fixture.scheduled.fetchSuccessors(for: occurrence.id)
        #expect(successors.map(\.scheduledDate) == [monday])
        #expect(successors.map(\.status) == [.planned])
        #expect(router.messages.isEmpty)

        presenter.refreshToday(today: sunday)

        #expect(presenter.emptyState == .restDay)
        #expect(try fixture.scheduled.fetchSuccessors(for: backlog.id).isEmpty)

        presenter.refreshIfScheduleChanged(today: monday)

        #expect(presenter.todayScheduledTaskRows.map(\.id) == successors.map(\.id))
    }

    @Test func homeMoveUsesTheSchedulerCalendarWhenThePresenterCalendarDiffers() throws {
        let fixture = try Fixture(useSwiftData: false)
        var presenterCalendar = fixture.calendar
        presenterCalendar.timeZone = try #require(TimeZone(secondsFromGMT: 7200))
        let start = try fixture.date(20)
        let now = try #require(fixture.calendar.date(byAdding: .hour, value: 12, to: start))
        let tomorrow = try fixture.date(21)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: start)
        try fixture.scheduled.save(occurrence)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: router, calendar: presenterCalendar
        )
        presenter.refreshToday(today: now)
        let row = try #require(presenter.todayScheduledTaskRows.first { $0.id == occurrence.id })

        presenter.onMoveToTomorrowTapped(row, at: now)

        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .postponed)
        #expect(try fixture.scheduled.fetchSuccessors(for: occurrence.id).map(\.scheduledDate) == [tomorrow])
        #expect(router.messages.isEmpty)
    }

    @Test(arguments: [3, 10])
    func homeMoveUsesTheNextCalendarDayAcrossDaylightSavingChanges(month: Int) throws {
        let zone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        let fixture = try Fixture(useSwiftData: true, timeZone: zone)
        let day = month == 3 ? 28 : 31
        let start = try #require(fixture.calendar.date(from: DateComponents(year: 2027, month: month, day: day)))
        let now = try #require(fixture.calendar.date(byAdding: .hour, value: 12, to: start))
        let tomorrow = try #require(fixture.calendar.dateInterval(of: .day, for: now)?.end)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: start)
        try fixture.scheduled.save(occurrence)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: router, calendar: fixture.calendar
        )
        presenter.refreshToday(today: now)
        let row = try #require(presenter.todayScheduledTaskRows.first { $0.id == occurrence.id })

        presenter.onMoveToTomorrowTapped(row, at: now)

        #expect(tomorrow.timeIntervalSince(start) == (month == 3 ? 23 : 25) * 3600)
        #expect(try fixture.scheduled.fetchSuccessors(for: occurrence.id).map(\.scheduledDate) == [tomorrow])
        #expect(router.messages.isEmpty)
    }

    @Test func homeKeepsTaskWhenTomorrowAlreadyHasTheSameTask() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let tomorrow = try fixture.date(21)
        let original = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(original)
        try fixture.scheduled.save(ScheduledTask(taskId: fixture.task.id, scheduledDate: tomorrow))
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: router, calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let row = try #require(presenter.todayScheduledTaskRows.first)

        presenter.onMoveToTomorrowTapped(row, at: today)

        #expect(presenter.todayScheduledTaskRows == [row])
        #expect(try fixture.scheduled.fetchSingle(for: original.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSuccessors(for: original.id).isEmpty)
        #expect(router.messages == [String(localized: "schedule.error.reschedule_duplicate")])
    }

    @Test func homeKeepsTaskTodayWhenTomorrowIsFull() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let tomorrow = try fixture.date(21)
        let original = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(original)
        let blocker = RoomTask(name: "Blocker", roomId: fixture.task.roomId, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: today)
        try fixture.tasks.save(blocker)
        let reservation = ScheduledTask(taskId: blocker.id, scheduledDate: tomorrow)
        try fixture.scheduled.save(reservation)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: router, calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let row = try #require(presenter.todayScheduledTaskRows.first { $0.id == original.id })

        presenter.onMoveToTomorrowTapped(row, at: today)

        #expect(presenter.todayScheduledTaskRows == [row])
        #expect(try fixture.scheduled.fetchSingle(for: original.id) == original)
        #expect(try fixture.scheduled.fetchSuccessors(for: original.id).isEmpty)
        #expect(try fixture.scheduled.fetchSingle(for: reservation.id) == reservation)
        #expect(router.messages == [String(localized: "schedule.error.reschedule_capacity")])
    }

    @Test(arguments: [false, true])
    func homeSkipFindsTheNextAvailableDayAndCanBeUndone(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let today = try fixture.date(20)
        let tomorrow = try fixture.date(21)
        let nextAvailableDay = try fixture.date(22)
        let original = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(original)
        let blocker = RoomTask(name: "Blocker", roomId: fixture.task.roomId, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: today)
        try fixture.tasks.save(blocker)
        try fixture.scheduled.save(ScheduledTask(taskId: blocker.id, scheduledDate: tomorrow))
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(
            interactor: HomeTestInteractor(fixture: fixture), router: router, calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let row = try #require(presenter.todayScheduledTaskRows.first { $0.id == original.id })

        presenter.onSkipTaskTapped(row, at: today)

        #expect(presenter.todayScheduledTaskRows.isEmpty)
        #expect(presenter.completedTaskCount == 0)
        #expect(presenter.todayEstimatedMinutes == 0)
        #expect(try fixture.scheduled.fetchSingle(for: original.id)?.status == .skipped)
        #expect(try fixture.scheduled.fetchSuccessors(for: original.id).map(\.scheduledDate) == [nextAvailableDay])
        #expect(try fixture.skipped.fetchAll().map(\.scheduledTaskId) == [original.id])
        #expect(router.messages.isEmpty)

        try fixture.coordinator.undoSkip(scheduledTaskId: original.id, restoredAt: today)
        presenter.refreshToday(today: today)

        #expect(presenter.todayScheduledTaskRows.contains(row))
        #expect(try fixture.scheduled.fetchSuccessors(for: original.id).map(\.status) == [.cancelled])
    }

    @Test(arguments: [false, true])
    func newWeekIsGeneratedOnHomeWithoutOpeningSchedule(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let sunday = try fixture.date(25)
        let monday = try fixture.date(26)
        let stale = ScheduledTask(taskId: fixture.task.id, scheduledDate: sunday)
        try fixture.scheduled.save(stale)
        let presenter = HomeViewPresenter(interactor: HomeTestInteractor(fixture: fixture), router: HomeTestRouter())

        presenter.refreshToday(today: monday)

        #expect(try fixture.scheduled.fetchSingle(for: stale.id)?.status == .postponed)
        #expect(try fixture.scheduled.fetchAll().contains { $0.status == .planned && $0.scheduledDate >= monday })
    }

    @Test(arguments: [false, true])
    func firstHomeLoadGeneratesAnEmptyPlan(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let presenter = HomeViewPresenter(interactor: HomeTestInteractor(fixture: fixture), router: HomeTestRouter())
        let today = try fixture.date(19)

        presenter.refreshToday(today: today)

        #expect(try fixture.scheduled.fetchAll().contains { $0.taskId == fixture.task.id && $0.status == .planned })
    }

    @Test func failedHomeRefreshKeepsPreviousDataAndExposesRetry() throws {
        let fixture = try Fixture(useSwiftData: false)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router)
        presenter.refreshToday(today: try fixture.date(19))
        let previousRows = presenter.todayScheduledTaskRows
        interactor.shouldFail = true

        presenter.refreshToday(today: try fixture.date(20))

        #expect(presenter.todayScheduledTaskRows == previousRows)
        #expect(presenter.scheduleLoadError != nil)
        #expect(!presenter.areTaskActionsEnabled)
        #expect(router.messages.isEmpty)
    }

    @Test func firstHomeLoadCanBeRetriedAfterFailure() throws {
        let fixture = try Fixture(useSwiftData: false)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        let today = try fixture.date(20)
        interactor.shouldFail = true

        presenter.refreshToday(today: today)

        #expect(presenter.scheduleLoadError != nil)
        #expect(!presenter.areTaskActionsEnabled)
        #expect(presenter.todayScheduledTaskRows.isEmpty)
        #expect(router.messages.isEmpty)

        presenter.refreshToday(today: today)
        #expect(presenter.scheduleLoadError != nil)
        interactor.shouldFail = false
        presenter.refreshToday(today: today)

        #expect(presenter.scheduleLoadError == nil)
        #expect(presenter.areTaskActionsEnabled)
        #expect(!presenter.todayScheduledTaskRows.isEmpty)
    }

    @Test func homeSetupActionRoutesToRooms() throws {
        let fixture = try Fixture(useSwiftData: false)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: HomeTestInteractor(fixture: fixture), router: router)

        presenter.onOpenRoomsTapped()

        #expect(router.roomsRequests == 1)
    }

    @Test func homeActivityReadCanBeRetriedWithoutDisablingTasks() throws {
        let fixture = try Fixture(useSwiftData: false)
        let interactor = HomeTestInteractor(fixture: fixture)
        let presenter = HomeViewPresenter(
            interactor: interactor, router: HomeTestRouter(), calendar: fixture.calendar
        )
        let today = try fixture.date(20)
        interactor.shouldFailHistoryRead = true

        presenter.refreshToday(today: today)

        #expect(presenter.isActivityUnavailable)
        #expect(presenter.scheduleLoadError == nil)
        #expect(presenter.areTaskActionsEnabled)

        interactor.shouldFailHistoryRead = false
        presenter.refreshToday(today: today)

        #expect(!presenter.isActivityUnavailable)
        #expect(presenter.gamificationStats != nil)
        #expect(presenter.areTaskActionsEnabled)
    }

    @Test(arguments: [false, true], [false, true])
    func homePreservesCompletionMovedToYesterday(useSwiftData: Bool, linked: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let today = try fixture.date(20)
        let yesterday = try fixture.date(19)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: today, status: .completed)
        if linked { try fixture.scheduled.save(occurrence) }
        let completion = CompletedTask(taskId: fixture.task.id,
                                       scheduledTaskId: linked ? occurrence.id : nil, completedAt: today)
        try fixture.completed.save(completion)
        let interactor = HomeTestInteractor(fixture: fixture)
        let presenter = HomeViewPresenter(
            interactor: interactor, router: HomeTestRouter(), calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let staleRow = try #require(presenter.todayScheduledTaskRows.first { $0.isCompleted })
        let edited = CompletedTask(id: completion.id, taskId: completion.taskId,
                                   scheduledTaskId: completion.scheduledTaskId, completedAt: yesterday)
        try fixture.completed.update(edited)

        presenter.onCompletionToggled(staleRow, at: today)

        #expect(try fixture.completed.fetchSingle(for: completion.id)?.completedAt == yesterday)
        #expect(interactor.mutationCallCount == 0)
        #expect(!presenter.todayScheduledTaskRows.contains(staleRow))
        #expect(presenter.completionCelebrationTrigger == 0)
    }

    @Test(arguments: [false, true])
    func failedHomeRefreshDisablesTaskActionsUntilRecovery(failSnapshot: Bool) throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(occurrence)
        let completion = CompletedTask(taskId: fixture.task.id, completedAt: today)
        try fixture.completed.save(completion)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        presenter.refreshToday(today: today)
        let plannedRow = try #require(presenter.todayScheduledTaskRows.first { !$0.isCompleted })
        let completedRow = try #require(presenter.todayScheduledTaskRows.first { $0.isCompleted })
        let edited = CompletedTask(id: completion.id, taskId: completion.taskId, completedAt: try fixture.date(19))
        try fixture.completed.update(edited)
        interactor.shouldFail = !failSnapshot
        interactor.shouldFailSnapshotRead = failSnapshot

        presenter.refreshToday(today: today)
        presenter.onCompletionToggled(completedRow, at: today)
        presenter.onCompletionToggled(plannedRow, at: today)
        presenter.onMoveToTomorrowTapped(plannedRow, at: today)
        presenter.onSkipTaskTapped(plannedRow, at: today)

        #expect(!presenter.areTaskActionsEnabled)
        #expect(interactor.mutationCallCount == 0)
        #expect(try fixture.completed.fetchSingle(for: completion.id)?.completedAt == edited.completedAt)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(presenter.scheduleLoadError != nil)
        #expect(router.messages.isEmpty)

        interactor.shouldFail = false
        interactor.shouldFailSnapshotRead = false
        presenter.refreshIfScheduleChanged(today: today)

        #expect(presenter.areTaskActionsEnabled)
        #expect(presenter.scheduleLoadError == nil)
        #expect(!presenter.todayScheduledTaskRows.contains(completedRow))
        presenter.onCompletionToggled(plannedRow, at: today)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .completed)
    }

    @Test(arguments: HomeTaskAction.allCases)
    func homeRejectsTaskMovedBeforeAction(action: HomeTaskAction) throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(occurrence)
        let interactor = HomeTestInteractor(fixture: fixture)
        let presenter = HomeViewPresenter(
            interactor: interactor, router: HomeTestRouter(), calendar: fixture.calendar
        )
        presenter.refreshToday(today: today)
        let staleRow = try #require(presenter.todayScheduledTaskRows.first)
        let moved = ScheduledTask(id: occurrence.id, taskId: occurrence.taskId,
                                  scheduledDate: try fixture.date(21), originalScheduledDate: today,
                                  createdAt: occurrence.createdAt, updatedAt: today)
        try fixture.scheduled.update(moved)

        switch action {
        case .complete: presenter.onCompletionToggled(staleRow, at: today)
        case .moveToTomorrow: presenter.onMoveToTomorrowTapped(staleRow, at: today)
        case .skip: presenter.onSkipTaskTapped(staleRow, at: today)
        }

        #expect(interactor.mutationCallCount == 0)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id) == moved)
        #expect(presenter.todayScheduledTaskRows.isEmpty)
    }

    @Test func homeBlocksTaskActionsWhenValidationReadFails() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(occurrence)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        presenter.refreshToday(today: today)
        let row = try #require(presenter.todayScheduledTaskRows.first)
        interactor.shouldFailSnapshotRead = true

        presenter.onCompletionToggled(row, at: today)

        #expect(!presenter.areTaskActionsEnabled)
        #expect(interactor.mutationCallCount == 0)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try fixture.completed.fetchAll().isEmpty)
        #expect(presenter.scheduleLoadError != nil)
        #expect(router.messages.isEmpty)
    }

    @Test func homeBlocksRepeatedActionsWhenSavedChangeCannotBeReloaded() throws {
        let fixture = try Fixture(useSwiftData: false)
        let today = try fixture.date(20)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: today)
        try fixture.scheduled.save(occurrence)
        let interactor = HomeTestInteractor(fixture: fixture)
        let router = HomeTestRouter()
        let presenter = HomeViewPresenter(interactor: interactor, router: router, calendar: fixture.calendar)
        presenter.refreshToday(today: today)
        let row = try #require(presenter.todayScheduledTaskRows.first)
        interactor.failSnapshotAfterCompletion = true

        presenter.onCompletionToggled(row, at: today)
        presenter.onCompletionToggled(row, at: today)
        presenter.onMoveToTomorrowTapped(row, at: today)
        presenter.onSkipTaskTapped(row, at: today)

        #expect(!presenter.areTaskActionsEnabled)
        #expect(interactor.mutationCallCount == 1)
        #expect(try fixture.completed.fetchAll(linkedTo: occurrence.id).count == 1)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .completed)
        #expect(presenter.completionCelebrationTrigger == 0)
        #expect(presenter.scheduleLoadError == String(localized: "schedule.error.saved_refresh_failed"))
        #expect(router.messages.isEmpty)

        interactor.failSnapshotAfterCompletion = false
        interactor.shouldFailSnapshotRead = false
        presenter.refreshIfScheduleChanged(today: today)
        #expect(presenter.scheduleLoadError == nil)
        #expect(presenter.areTaskActionsEnabled)
        #expect(presenter.todayScheduledTaskRows.first { $0.id == occurrence.id }?.isCompleted == true)
        #expect(interactor.mutationCallCount == 1)
    }

    @Test func failedRolloverLeavesPlanUntouchedAndCanBeRetried() throws {
        let fixture = try Fixture(useSwiftData: false)
        let repository = FailingScheduledRepository()
        let scheduled = ScheduledTaskManager(repository: repository)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(19))
        try scheduled.save(occurrence)
        let completionTransaction = MockCompletionTransactionRepository(
            scheduledRepository: repository.base, completedRepository: MockCompletedTaskRepository(items: [])
        )
        let skipTransaction = MockSkipTransactionRepository(
            scheduledRepository: repository.base, skippedRepository: MockSkippedTaskRepository()
        )
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: fixture.tasks, scheduledTaskManager: scheduled, completedTaskManager: fixture.completed,
            skippedTaskManager: fixture.skipped,
            completionTransaction: CompletionTransactionManager(repository: completionTransaction),
            skipTransaction: SkipTransactionManager(repository: skipTransaction), calendar: fixture.calendar
        )

        #expect(throws: TestError.failed) {
            try coordinator.ensureCurrent(today: fixture.date(20), dailyLimit: 30)
        }
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        repository.shouldFail = false
        try coordinator.ensureCurrent(today: fixture.date(20), dailyLimit: 30)
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .postponed)
    }

    @Test func currentPlanChecksOnlyRelevantPlannedOccurrences() throws {
        let fixture = try Fixture(useSwiftData: false)
        let repository = FailingScheduledRepository()
        repository.shouldFail = false
        let scheduled = ScheduledTaskManager(repository: repository)
        let today = try fixture.date(20)
        try scheduled.save(ScheduledTask(taskId: fixture.task.id, scheduledDate: today))
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: fixture.tasks, scheduledTaskManager: scheduled, completedTaskManager: fixture.completed,
            skippedTaskManager: fixture.skipped,
            completionTransaction: CompletionTransactionManager(repository: MockCompletionTransactionRepository(
                scheduledRepository: repository.base, completedRepository: MockCompletedTaskRepository(items: [])
            )),
            skipTransaction: SkipTransactionManager(repository: MockSkipTransactionRepository(
                scheduledRepository: repository.base, skippedRepository: MockSkippedTaskRepository()
            )), calendar: fixture.calendar
        )

        try coordinator.ensureCurrent(today: today, dailyLimit: 30)

        #expect(repository.plannedFetchCount == 1)
        #expect(repository.allFetchCount == 0)
        #expect(repository.plannedBefore == (try fixture.date(26)))
    }

    private enum TestError: Error { case failed }

    @MainActor
    enum HomeTaskAction: CaseIterable {
        case complete
        case moveToTomorrow
        case skip
    }

    private final class FailingScheduledRepository: ScheduledTaskRepository {
        let base = MockScheduledTaskRepository()
        var shouldFail = true
        private(set) var allFetchCount = 0
        private(set) var plannedFetchCount = 0
        private(set) var plannedBefore: Date?
        func fetchAll() throws -> [ScheduledTaskEntity] {
            allFetchCount += 1
            return try base.fetchAll()
        }
        func fetchPlanned(before endDate: Date) throws -> [ScheduledTaskEntity] {
            plannedFetchCount += 1
            plannedBefore = endDate
            return try base.fetchPlanned(before: endDate)
        }
        func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTaskEntity] {
            try base.fetchAll(from: startDate, through: endDate)
        }
        func fetchAll(for taskId: UUID) throws -> [ScheduledTaskEntity] { try base.fetchAll(for: taskId) }
        func fetchSingle(for id: UUID) throws -> ScheduledTaskEntity? { try base.fetchSingle(for: id) }
        func save(_ item: ScheduledTaskEntity) throws { try base.save(item) }
        func update(_ item: ScheduledTaskEntity) throws { try base.update(item) }
        func delete(_ item: ScheduledTaskEntity) throws { try base.delete(item) }
        func apply(updates: [ScheduledTaskEntity], insertions: [ScheduledTaskEntity]) throws {
            if shouldFail { throw TestError.failed }
            try base.apply(updates: updates, insertions: insertions)
        }
    }

    private final class HomeTestInteractor: HomeInteractor {
        let fixture: Fixture
        var shouldFail = false
        var shouldFailSnapshotRead = false
        var shouldFailHistoryRead = false
        var failSnapshotAfterCompletion = false
        private(set) var mutationCallCount = 0
        var onboardingCompletionToken: Int { 0 }
        var scheduleRevision: Int { 0 }
        init(fixture: Fixture) { self.fixture = fixture }
        func ensureScheduleCurrent(today: Date) throws {
            if shouldFail { throw TestError.failed }
            try fixture.coordinator.ensureCurrent(today: today, dailyLimit: 30)
        }
        func fetchScheduleSnapshot(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot {
            if shouldFailSnapshotRead { throw TestError.failed }
            return try ScheduleReadService(rooms: fixture.rooms, tasks: fixture.tasks, scheduled: fixture.scheduled,
                                           completions: fixture.completed).fetch(today: today, calendar: calendar)
        }
        func fetchHomeActivityStats(
            schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar
        ) throws -> GamificationStats {
            if shouldFailHistoryRead { throw TestError.failed }
            return GamificationService.makeStats(
                completions: try fixture.completed.fetchAll(), schedule: schedule, now: now, calendar: calendar
            )
        }
        func completeScheduledTask(id: UUID, completedAt: Date, measuredDuration: Int?) throws {
            mutationCallCount += 1
            try fixture.coordinator.complete(scheduledTaskId: id, completedAt: completedAt, recordedAt: completedAt,
                                             measuredDuration: measuredDuration)
            if failSnapshotAfterCompletion { shouldFailSnapshotRead = true }
        }
        func undoCompletion(id: UUID, historyOnlyCompletionID: UUID?, undoneAt: Date, dailyLimit: Int) throws {
            mutationCallCount += 1
            try fixture.coordinator.undoCompletion(id: id, historyOnlyCompletionID: historyOnlyCompletionID,
                                                   undoneAt: undoneAt, dailyLimit: dailyLimit)
        }
        func moveScheduledTaskToTomorrow(id: UUID, at date: Date) throws {
            mutationCallCount += 1
            try fixture.coordinator.moveToTomorrow(scheduledTaskId: id, at: date, dailyLimit: dailyScheduleLimit())
        }
        func skipScheduledTask(id: UUID, skippedAt: Date, dailyLimit: Int) throws -> ScheduleMutation {
            mutationCallCount += 1
            return try fixture.coordinator.skip(scheduledTaskId: id, skippedAt: skippedAt, dailyLimit: dailyLimit)
        }
        func dailyScheduleLimit() throws -> Int { 30 }
    }

    private final class HomeTestRouter: HomeRouter {
        var messages: [String] = []
        private(set) var roomsRequests = 0
        private(set) var scheduleRequests = 0
        func dismissScreen() {}
        func presentDevSettings() {}
        func showRooms() { roomsRequests += 1 }
        func showSchedule() { scheduleRequests += 1 }
        func showError(message: String) { messages.append(message) }
    }

    @MainActor
    private struct Stores {
        let rooms: RoomManager
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completed: CompletedTaskManager
        let skipped: SkippedTaskManager
        let completionTransaction: any CompletionTransactionRepository
        let skipTransaction: any SkipTransactionRepository
    }

    @MainActor
    private struct Fixture {
        let calendar: Calendar
        let task: RoomTask
        let rooms: RoomManager
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completed: CompletedTaskManager
        let skipped: SkippedTaskManager
        let coordinator: CleaningScheduleCoordinator

        init(useSwiftData: Bool, timeZone: TimeZone = TimeZone(secondsFromGMT: 0) ?? .current) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let room = Room(name: "Kitchen", kind: .kitchen)
            let stores = try useSwiftData ? Self.swiftData() : Self.mock()
            try stores.rooms.save(room)
            let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 1)))
            let task = RoomTask(name: "Task", roomId: room.id, frequency: .daily,
                                estimatedDuration: .fifteenMinutes, createdAt: start)
            try stores.tasks.save(task)
            self.calendar = calendar
            self.task = task
            rooms = stores.rooms
            tasks = stores.tasks
            scheduled = stores.scheduled
            completed = stores.completed
            skipped = stores.skipped
            coordinator = CleaningScheduleCoordinator(
                roomTaskManager: stores.tasks, scheduledTaskManager: stores.scheduled,
                completedTaskManager: stores.completed, skippedTaskManager: stores.skipped,
                completionTransaction: CompletionTransactionManager(repository: stores.completionTransaction),
                skipTransaction: SkipTransactionManager(repository: stores.skipTransaction),
                calendar: calendar
            )
        }

        func date(_ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
        }

        private static func mock() -> Stores {
            let rooms = MockRoomRepository(items: [])
            let scheduled = MockScheduledTaskRepository()
            let completed = MockCompletedTaskRepository(items: [])
            let skipped = MockSkippedTaskRepository()
            skipped.items = []
            return Stores(
                rooms: RoomManager(repository: rooms),
                tasks: RoomTaskManager(taskRepository: MockRoomTaskRepository(items: []), roomRepository: rooms),
                scheduled: ScheduledTaskManager(repository: scheduled),
                completed: CompletedTaskManager(repository: completed),
                skipped: SkippedTaskManager(repository: skipped),
                completionTransaction: MockCompletionTransactionRepository(
                    scheduledRepository: scheduled, completedRepository: completed
                ),
                skipTransaction: MockSkipTransactionRepository(
                    scheduledRepository: scheduled, skippedRepository: skipped
                )
            )
        }

        private static func swiftData() throws -> Stores {
            let container = try ModelContainer(for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
                                               CompletedTaskEntity.self, SkippedTaskEntity.self,
                                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let rooms = SwiftDataRoomRepository(container: container)
            return Stores(
                rooms: RoomManager(repository: rooms),
                tasks: RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                       roomRepository: rooms),
                scheduled: ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container)),
                completed: CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container)),
                skipped: SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container)),
                completionTransaction: SwiftDataCompletionTransactionRepository(container: container),
                skipTransaction: SwiftDataSkipTransactionRepository(container: container)
            )
        }
    }
}
