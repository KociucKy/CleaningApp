import Foundation
import Testing
@testable import CleaningApp

// MARK: - WeeklyRecurrenceTests

@Suite(.tags(.home, .critical))
@MainActor
struct WeeklyRecurrenceTests {
    private let service = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func completionEarlierInWeekFulfillsWeeklyQuota() throws {
        let task = try makeTask(times: 1, createdDay: 1)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 19))

        let mutation = service.makeMutation(input: try input(task: task, today: 20, completions: [completion]))

        #expect(mutation.occurrencesToCreate.isEmpty)
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    @Test func completionAndReservationBothCountAcrossRefreshes() throws {
        let task = try makeTask(times: 3, createdDay: 1)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 19))
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 23))
        let initial = try input(task: task, today: 20, completions: [completion], scheduled: [reservation])

        let first = service.makeMutation(input: initial)
        #expect(first.occurrencesToCreate.count == 1)
        #expect(first.occurrencesToUpdate.isEmpty)

        let refreshed = try input(
            task: task, today: 20, completions: [completion],
            scheduled: [reservation] + first.occurrencesToCreate
        )
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func newTaskQuotaRemainsBasedOnItsFirstPartialWeek() throws {
        let task = try makeTask(times: 3, createdDay: 21)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 21))

        let mutation = service.makeMutation(input: try input(task: task, today: 22, completions: [completion]))

        #expect(mutation.occurrencesToCreate.count == 1)
        var occurrence = try #require(mutation.occurrencesToCreate.first)
        let secondCompletion = CompletedTask(taskId: task.id, scheduledTaskId: occurrence.id,
                                             completedAt: occurrence.scheduledDate)
        occurrence.status = .completed
        let refreshed = try input(task: task, today: 23, completions: [completion, secondCompletion],
                                  scheduled: [occurrence])
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func completionInPreviousWeekDoesNotReduceCurrentWeekQuota() throws {
        let task = try makeTask(times: 1, createdDay: 1)
        let completion = CompletedTask(taskId: task.id, completedAt: try date(day: 18))

        let mutation = service.makeMutation(input: try input(task: task, today: 19, completions: [completion]))

        #expect(mutation.occurrencesToCreate.count == 1)
    }

    @Test func earlyCompletionOfFutureReservationCountsOnlyOnce() throws {
        let task = try makeTask(times: 2, createdDay: 1)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 23), status: .completed)
        let completion = CompletedTask(taskId: task.id, scheduledTaskId: occurrence.id, completedAt: try date(day: 19))

        let mutation = service.makeMutation(
            input: try input(task: task, today: 20, completions: [completion], scheduled: [occurrence])
        )

        #expect(mutation.occurrencesToCreate.count == 1)
    }

    @Test func movedOccurrenceCountsTowardItsOriginalWeek() throws {
        let task = try makeTask(times: 2, createdDay: 1)
        let original = ScheduledTask(taskId: task.id, scheduledDate: try date(day: 19), status: .postponed)
        let futureDate = try #require(calendar.date(byAdding: .day, value: 14, to: date(day: 19)))
        let moved = ScheduledTask(taskId: task.id, scheduledDate: futureDate, sourceOccurrenceId: original.id)

        let mutation = service.makeMutation(input: try input(task: task, today: 21, scheduled: [original, moved]))

        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    private func makeTask(times: Int, createdDay: Int) throws -> RoomTask {
        RoomTask(name: "Task", roomId: UUID(), frequency: .timesPerWeek(times),
                 estimatedDuration: .fifteenMinutes, createdAt: try date(day: createdDay))
    }

    private func input(
        task: RoomTask,
        today: Int,
        completions: [CompletedTask] = [],
        scheduled: [ScheduledTask] = []
    ) throws -> SchedulingInput {
        SchedulingInput(tasks: [task], scheduledTasks: scheduled, completedTasks: completions,
                        skippedTasks: [], today: try date(day: today), dailyLimit: 120, calendar: calendar)
    }

    private func date(day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
    }
}
