import Foundation
import Testing
@testable import CleaningApp

// MARK: - ReplanScheduleTests

@Suite(.tags(.home, .critical))
@MainActor
struct ReplanScheduleTests {
    private let scheduler = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func frequencyDecreaseRemovesAutomaticWorkButPreservesHistoryAndMovedTask() throws {
        let task = try makeTask(frequency: .timesPerWeek(1))
        let completed = CompletedTask(taskId: task.id, completedAt: try date(19))
        let original = ScheduledTask(taskId: task.id, scheduledDate: try date(20))
        let another = ScheduledTask(taskId: task.id, scheduledDate: try date(21))
        let movedSource = ScheduledTask(taskId: task.id, scheduledDate: try date(22), status: .postponed)
        let moved = ScheduledTask(taskId: task.id, scheduledDate: try date(25), sourceOccurrenceId: movedSource.id)
        let initial = try input(tasks: [task], scheduled: [original, another, movedSource, moved],
                                completed: [completed])

        let mutation = scheduler.makeReplanMutation(input: initial, taskIDs: [task.id])

        #expect(Set(mutation.occurrencesToUpdate.map(\.id)) == [original.id, another.id])
        #expect(mutation.occurrencesToUpdate.allSatisfy { $0.status == .cancelled })
        #expect(mutation.occurrencesToCreate.isEmpty)
    }

    @Test func frequencyIncreaseRespectsCompletionAndManualReservations() throws {
        let task = try makeTask(frequency: .daily)
        let completed = CompletedTask(taskId: task.id, completedAt: try date(19))
        let old = ScheduledTask(taskId: task.id, scheduledDate: try date(21))
        let movedSource = ScheduledTask(taskId: task.id, scheduledDate: try date(22), status: .postponed)
        let moved = ScheduledTask(taskId: task.id, scheduledDate: try date(25), sourceOccurrenceId: movedSource.id)
        let initial = try input(tasks: [task], scheduled: [old, movedSource, moved], completed: [completed])

        let mutation = scheduler.makeReplanMutation(input: initial, taskIDs: [task.id])

        #expect(mutation.occurrencesToUpdate.first(where: { $0.id == old.id })?.status == .cancelled)
        #expect(!mutation.occurrencesToUpdate.contains { $0.id == moved.id || $0.id == movedSource.id })
        #expect(mutation.occurrencesToCreate.count == 5)
        #expect(!mutation.occurrencesToCreate.contains {
            calendar.isDate($0.scheduledDate, inSameDayAs: moved.scheduledDate)
        })
        #expect(!mutation.occurrencesToCreate.contains {
            calendar.isDate($0.scheduledDate, inSameDayAs: completed.completedAt)
        })
    }

    @Test func lowerLimitReallocatesAutomaticWorkAroundMovedTasks() throws {
        let first = try makeTask(frequency: .timesPerWeek(1))
        let second = try makeTask(frequency: .timesPerWeek(1))
        let protected = try makeTask(frequency: .timesPerWeek(1))
        let firstPlan = ScheduledTask(taskId: first.id, scheduledDate: try date(19))
        let secondPlan = ScheduledTask(taskId: second.id, scheduledDate: try date(19))
        let source = ScheduledTask(taskId: protected.id, scheduledDate: try date(20), status: .postponed)
        let moved = ScheduledTask(taskId: protected.id, scheduledDate: try date(19), sourceOccurrenceId: source.id)
        let initial = try input(tasks: [first, second, protected], scheduled: [firstPlan, secondPlan, source, moved])

        let mutation = scheduler.makeReplanMutation(input: initial)

        #expect(Set(mutation.occurrencesToUpdate.map(\.id)) == [firstPlan.id, secondPlan.id])
        #expect(!mutation.occurrencesToUpdate.contains { $0.id == moved.id })
        #expect(mutation.occurrencesToCreate.count == 2)
        let planned = mutation.occurrencesToCreate + [moved]
        for day in 19 ... 25 {
            let date = try date(day)
            #expect(planned.filter { calendar.isDate($0.scheduledDate, inSameDayAs: date) }.count <= 2)
        }
    }

    @Test func taskSpecificReplanKeepsOtherTasksAndFutureWeeksUntouched() throws {
        let target = try makeTask(frequency: .timesPerWeek(1))
        let other = try makeTask(frequency: .timesPerWeek(1))
        let current = ScheduledTask(taskId: target.id, scheduledDate: try date(22))
        let nextWeek = ScheduledTask(taskId: target.id, scheduledDate: try date(26))
        let otherPlan = ScheduledTask(taskId: other.id, scheduledDate: try date(23))
        let input = try input(tasks: [target, other], scheduled: [current, nextWeek, otherPlan])

        let mutation = scheduler.makeReplanMutation(input: input, taskIDs: [target.id])

        #expect(mutation.occurrencesToUpdate.map(\.id) == [current.id])
        #expect(!mutation.occurrencesToCreate.contains { $0.taskId == other.id })
    }

    @Test func loweredLimitDoesNotMoveProtectedOccurrencesThatAlreadyExceedIt() throws {
        let first = try makeTask(frequency: .timesPerWeek(1))
        let second = try makeTask(frequency: .timesPerWeek(1))
        let firstSource = ScheduledTask(taskId: first.id, scheduledDate: try date(20), status: .postponed)
        let secondSource = ScheduledTask(taskId: second.id, scheduledDate: try date(21), status: .postponed)
        let firstMoved = ScheduledTask(taskId: first.id, scheduledDate: try date(19),
                                       sourceOccurrenceId: firstSource.id)
        let secondMoved = ScheduledTask(taskId: second.id, scheduledDate: try date(19),
                                        sourceOccurrenceId: secondSource.id)
        let initial = try input(tasks: [first, second], scheduled: [firstSource, secondSource, firstMoved, secondMoved],
                                dailyLimit: 10)

        let mutation = scheduler.makeReplanMutation(input: initial)

        #expect(mutation == ScheduleMutation())
    }

    @Test func replanIncludesLastDayWithNonMidnightTimestamp() throws {
        let task = try makeTask(frequency: .timesPerWeek(1))
        let lateSunday = try #require(calendar.date(byAdding: .hour, value: 18, to: date(25)))
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: lateSunday)
        let input = try input(tasks: [task], scheduled: [occurrence])

        let mutation = scheduler.makeReplanMutation(input: input, taskIDs: [task.id])

        #expect(mutation.occurrencesToUpdate.first(where: { $0.id == occurrence.id })?.status == .cancelled)
    }

    private func makeTask(frequency: Frequency) throws -> RoomTask {
        RoomTask(name: "Task", roomId: UUID(), frequency: frequency,
                 estimatedDuration: .fifteenMinutes, createdAt: try date(1))
    }

    private func input(
        tasks: [RoomTask], scheduled: [ScheduledTask], completed: [CompletedTask] = [], dailyLimit: Int = 30
    ) throws -> SchedulingInput {
        SchedulingInput(tasks: tasks, scheduledTasks: scheduled, completedTasks: completed, skippedTasks: [],
                        today: try date(19), dailyLimit: dailyLimit, calendar: calendar)
    }

    private func date(_ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
    }
}
