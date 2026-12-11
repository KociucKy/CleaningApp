import Foundation
import Testing
@testable import CleaningApp

// MARK: - LongIntervalRecurrenceTests

@Suite(.tags(.home, .critical))
@MainActor
struct LongIntervalRecurrenceTests {
    private let service = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func weeklyIntervalIsPlacedOnDueSunday() throws {
        let task = try makeTask(frequency: .everyOtherWeek)
        let initial = try input(task: task, completion: date(2026, 10, 11), today: date(2026, 10, 19))

        let mutation = service.makeMutation(input: initial)

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate) == [try date(2026, 10, 25)])
        let refreshed = try input(task: task, completion: date(2026, 10, 11), today: date(2026, 10, 19),
                                  scheduled: mutation.occurrencesToCreate)
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func monthlyIntervalUsesDueDayWhenItFallsWithinWeek() throws {
        let task = try makeTask(frequency: .quarterly)
        let input = try input(task: task, completion: date(2026, 7, 23), today: date(2026, 10, 19))

        #expect(service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate) == [
            try date(2026, 10, 23)
        ])
    }

    @Test func fullDueDayUsesNextAvailableDayBeforeAnyEarlierDay() throws {
        let task = try makeTask(frequency: .quarterly)
        let blocker = try makeBlocker()
        let reserved = ScheduledTask(taskId: blocker.id, scheduledDate: try date(2026, 10, 23))
        let input = try input(task: task, completion: date(2026, 7, 23), today: date(2026, 10, 19),
                              scheduled: [reserved], otherTasks: [blocker])

        let targetDates = service.makeMutation(input: input).occurrencesToCreate
            .filter { $0.taskId == task.id }.map(\.scheduledDate)
        #expect(targetDates == [try date(2026, 10, 24)])
    }

    @Test func fullDueSundayUsesClosestEarlierDay() throws {
        let task = try makeTask(frequency: .everyOtherWeek)
        let blocker = try makeBlocker()
        let reserved = ScheduledTask(taskId: blocker.id, scheduledDate: try date(2026, 10, 25))
        let initial = try input(task: task, completion: date(2026, 10, 11), today: date(2026, 10, 19),
                                scheduled: [reserved], otherTasks: [blocker])

        let mutation = service.makeMutation(input: initial)
        let targetDates = mutation.occurrencesToCreate.filter { $0.taskId == task.id }.map(\.scheduledDate)
        #expect(targetDates == [try date(2026, 10, 24)])
        let refreshed = try input(task: task, completion: date(2026, 10, 11), today: date(2026, 10, 19),
                                  scheduled: [reserved] + mutation.occurrencesToCreate, otherTasks: [blocker])
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func dueAfterCurrentWeekDoesNotCreateAnEarlyOccurrence() throws {
        let task = try makeTask(frequency: .everyOtherWeek)
        let input = try input(task: task, completion: date(2026, 10, 12), today: date(2026, 10, 19))

        #expect(service.makeMutation(input: input).occurrencesToCreate.isEmpty)
    }

    @Test func overdueIntervalStartsToday() throws {
        let task = try makeTask(frequency: .everyOtherWeek)
        let input = try input(task: task, completion: date(2026, 10, 1), today: date(2026, 10, 19))

        #expect(service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate) == [
            try date(2026, 10, 19)
        ])
    }

    @Test func endOfMonthUsesCalendarArithmetic() throws {
        let task = try makeTask(frequency: .everyXMonths(1))
        let input = try input(task: task, completion: date(2028, 1, 31), today: date(2028, 2, 28))

        #expect(service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate) == [
            try date(2028, 2, 29)
        ])
    }

    @Test func existingReservationIsPreserved() throws {
        let task = try makeTask(frequency: .everyOtherWeek)
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 10, 25))
        let input = try input(task: task, completion: date(2026, 10, 11), today: date(2026, 10, 19),
                              scheduled: [reservation])

        #expect(service.makeMutation(input: input) == ScheduleMutation())
    }

    @Test func futureReservationWithinIntervalCoversDueOccurrence() throws {
        let task = try makeTask(frequency: .quarterly)
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(2027, 1, 22))
        let input = try input(task: task, completion: date(2026, 7, 23), today: date(2026, 10, 19),
                              scheduled: [reservation])

        #expect(service.makeMutation(input: input) == ScheduleMutation())
    }

    @Test func futureReservationAfterFullIntervalDoesNotSuppressCurrentOccurrence() throws {
        let task = try makeTask(frequency: .quarterly)
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(2027, 1, 23))
        let input = try input(task: task, completion: date(2026, 7, 23), today: date(2026, 10, 19),
                              scheduled: [reservation])

        let mutation = service.makeMutation(input: input)
        #expect(mutation.occurrencesToCreate.map(\.scheduledDate) == [try date(2026, 10, 23)])
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    private func makeTask(frequency: Frequency) throws -> RoomTask {
        RoomTask(name: "Windows", roomId: UUID(), frequency: frequency,
                 estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 1, 1))
    }

    private func makeBlocker() throws -> RoomTask {
        RoomTask(name: "Blocker", roomId: UUID(), frequency: .yearly,
                 estimatedDuration: .thirtyMinutes, createdAt: try date(2026, 1, 1))
    }

    private func input(
        task: RoomTask, completion: Date, today: Date, scheduled: [ScheduledTask] = [], otherTasks: [RoomTask] = []
    ) throws -> SchedulingInput {
        SchedulingInput(tasks: [task] + otherTasks, scheduledTasks: scheduled,
                        completedTasks: [CompletedTask(taskId: task.id, completedAt: completion)],
                        skippedTasks: [], today: today, dailyLimit: 30, calendar: calendar)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }
}
