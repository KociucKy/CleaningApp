import Foundation
import Testing
@testable import CleaningApp

// MARK: - DayIntervalRecurrenceTests

@Suite(.tags(.home, .critical))
@MainActor
struct DayIntervalRecurrenceTests {
    private let service = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func recentCompletionAnchorsCadenceAcrossWeekBoundary() throws {
        let task = try makeTask(createdDay: 1)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 18))
        let initial = try input(task: task, today: 19, completions: [completion])

        let mutation = service.makeMutation(input: initial)

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate).sorted() == [try date(day: 21), try date(day: 24)])
        let refreshed = try input(
            task: task, today: 19, completions: [completion], scheduled: mutation.occurrencesToCreate
        )
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func existingReservationAnchorsNextOccurrenceAndIsNotMoved() throws {
        let task = try makeTask(createdDay: 1)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 18))
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 22))

        let mutation = service.makeMutation(
            input: try input(task: task, today: 19, completions: [completion], scheduled: [reservation])
        )

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate) == [try date(day: 25)])
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    @Test func futureReservationOutsideWeekPreventsDuplicateNearBoundary() throws {
        let task = try makeTask(createdDay: 1)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 22))
        let nextWeek = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 26))

        let mutation = service.makeMutation(
            input: try input(task: task, today: 23, completions: [completion], scheduled: [nextWeek])
        )

        #expect(mutation.occurrencesToCreate.isEmpty)
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    @Test func noActivityStartsOnActivationDayThenRepeatsByInterval() throws {
        let task = try makeTask(createdDay: 21)

        let mutation = service.makeMutation(input: try input(task: task, today: 19))

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate).sorted() == [try date(day: 21), try date(day: 24)])
    }

    @Test func linkedEarlyCompletionUsesActualCompletionDate() throws {
        let task = try makeTask(createdDay: 1)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 24), status: .completed)
        let completion = CompletedTask(taskId: task.id, scheduledTaskId: occurrence.id, completedAt: try date(day: 19))

        let mutation = service.makeMutation(
            input: try input(task: task, today: 20, completions: [completion], scheduled: [occurrence])
        )

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate).sorted() == [try date(day: 22), try date(day: 25)])
    }

    @Test func prefersLongerGapWhenPreferredDayIsFull() throws {
        let fixture = try capacityFixture(blockedDays: [19, 21, 23, 24, 25])
        let mutation = service.makeMutation(input: fixture.input)

        let targetDates = mutation.occurrencesToCreate.filter { $0.taskId == fixture.task.id }.map(\.scheduledDate)
        #expect(targetDates == [try date(day: 22)])
        let refreshed = SchedulingInput(
            tasks: fixture.input.tasks,
            scheduledTasks: fixture.input.scheduledTasks + mutation.occurrencesToCreate,
            completedTasks: fixture.input.completedTasks,
            skippedTasks: [], today: fixture.input.today, dailyLimit: 30, calendar: calendar
        )
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func mayUseShorterGapWhenNoOtherDayHasCapacity() throws {
        let fixture = try capacityFixture(blockedDays: [19, 21, 22, 23, 24, 25])
        let mutation = service.makeMutation(input: fixture.input)

        let targetDates = mutation.occurrencesToCreate.filter { $0.taskId == fixture.task.id }.map(\.scheduledDate)
        #expect(targetDates == [try date(day: 20)])
        let refreshed = SchedulingInput(
            tasks: fixture.input.tasks,
            scheduledTasks: fixture.input.scheduledTasks + mutation.occurrencesToCreate,
            completedTasks: fixture.input.completedTasks,
            skippedTasks: [], today: fixture.input.today, dailyLimit: 30, calendar: calendar
        )
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func overdueWorkCoalescesWithRegularCadence() throws {
        let task = try makeTask(createdDay: 1)
        let overdue = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 18), status: .postponed)
        let initial = try input(task: task, today: 19, scheduled: [overdue])

        let mutation = service.makeMutation(input: initial)

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate).sorted() == [
            try date(day: 19), try date(day: 22), try date(day: 25)
        ])
        #expect(mutation.occurrencesToCreate.first(where: { $0.sourceOccurrenceId == overdue.id }) != nil)
        let refreshed = try input(task: task, today: 19, scheduled: [overdue] + mutation.occurrencesToCreate)
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func cadenceUsesCalendarDaysAcrossDaylightSavingTime() throws {
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let previous = try makeDate(calendar: localCalendar, year: 2026, month: 3, day: 7)
        let monday = try makeDate(calendar: localCalendar, year: 2026, month: 3, day: 9)
        let task = RoomTask(name: "Plants", roomId: UUID(), frequency: .everyXDays(3),
                            estimatedDuration: .fifteenMinutes, createdAt: previous)
        let input = SchedulingInput(tasks: [task], scheduledTasks: [],
                                    completedTasks: [CompletedTask(taskId: task.id, completedAt: previous)],
                                    skippedTasks: [], today: monday, dailyLimit: 30, calendar: localCalendar)

        let dates = service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate).sorted()

        #expect(dates == [
            try makeDate(calendar: localCalendar, year: 2026, month: 3, day: 10),
            try makeDate(calendar: localCalendar, year: 2026, month: 3, day: 13)
        ])
    }

    @Test func cadenceContinuesAcrossYearBoundary() throws {
        let previous = try makeDate(calendar: calendar, year: 2026, month: 12, day: 27)
        let monday = try makeDate(calendar: calendar, year: 2026, month: 12, day: 28)
        let task = RoomTask(name: "Plants", roomId: UUID(), frequency: .everyXDays(3),
                            estimatedDuration: .fifteenMinutes, createdAt: previous)
        let input = SchedulingInput(tasks: [task], scheduledTasks: [],
                                    completedTasks: [CompletedTask(taskId: task.id, completedAt: previous)],
                                    skippedTasks: [], today: monday, dailyLimit: 30, calendar: calendar)

        let dates = service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate).sorted()

        #expect(dates == [
            try makeDate(calendar: calendar, year: 2026, month: 12, day: 30),
            try makeDate(calendar: calendar, year: 2027, month: 1, day: 2)
        ])
    }

    @Test func longerDayIntervalsWaitForTheirDueDate() throws {
        let previous = try date(day: 18)
        let task = RoomTask(name: "Plants", roomId: UUID(), frequency: .everyXDays(7),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(day: 1))
        let completion = CompletedTask(taskId: task.id, completedAt: previous)

        let mutation = service.makeMutation(input: try input(task: task, today: 19, completions: [completion]))

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate) == [try date(day: 25)])
    }

    private func capacityFixture(blockedDays: [Int]) throws -> (task: RoomTask, input: SchedulingInput) {
        let task = try makeTask(createdDay: 1)
        let blocker = RoomTask(name: "Blocker", roomId: UUID(), frequency: .yearly,
                               estimatedDuration: .thirtyMinutes, createdAt: try date(day: 1))
        let reservations = try blockedDays.map { day in
            ScheduledTask(taskId: blocker.id, scheduledDate: try date(day: day))
        }
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 18))
        return (task, SchedulingInput(tasks: [task, blocker], scheduledTasks: reservations,
                                      completedTasks: [completion], skippedTasks: [], today: try date(day: 19),
                                      dailyLimit: 30, calendar: calendar))
    }

    private func makeTask(createdDay: Int) throws -> RoomTask {
        RoomTask(name: "Plants", roomId: UUID(), frequency: .everyXDays(3),
                 estimatedDuration: .fifteenMinutes, createdAt: try date(day: createdDay))
    }

    private func input(
        task: RoomTask, today: Int, completions: [CompletedTask] = [], scheduled: [ScheduledTask] = []
    ) throws -> SchedulingInput {
        SchedulingInput(tasks: [task], scheduledTasks: scheduled, completedTasks: completions,
                        skippedTasks: [], today: try date(day: today), dailyLimit: 120, calendar: calendar)
    }

    private func date(day: Int) throws -> Date {
        try makeDate(calendar: calendar, year: 2026, month: 10, day: day)
    }

    private func makeDate(calendar: Calendar, year: Int, month: Int, day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }
}
