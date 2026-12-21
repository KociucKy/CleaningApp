import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - MonthlyQuotaBoundaryTests

@Suite(.tags(.home, .critical))
@MainActor
struct MonthlyQuotaBoundaryTests {
    private let service = SchedulingService()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    @Test func monthEndWorkStaysInItsMonth() throws {
        let task = try makeTask(quota: 1)
        let input = try makeInput(task: task, today: date(2026, 10, 26))

        let mutation = service.makeMutation(input: input)

        let occurrence = try #require(mutation.occurrencesToCreate.first)
        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(occurrence.scheduledDate >= (try date(2026, 10, 26)))
        #expect(occurrence.scheduledDate <= (try date(2026, 10, 31)))
    }

    @Test func eachMonthHasItsOwnQuotaAndAllocationWindow() throws {
        let task = try makeTask(quota: 16)
        let completed = try (1 ... 15).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2026, 10, day))
        }
        let initial = try makeInput(task: task, today: date(2026, 10, 26), completed: completed)

        let mutation = service.makeMutation(input: initial)
        let dates = mutation.occurrencesToCreate.map(\.scheduledDate).sorted()

        try #require(dates.count == 2)
        #expect(dates[0] <= (try date(2026, 10, 31)))
        #expect(dates[1] == (try date(2026, 11, 1)))
        let refreshed = try makeInput(task: task, today: date(2026, 10, 26), completed: completed,
                                      scheduled: mutation.occurrencesToCreate)
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func priorMonthCompletionsDoNotFulfillNewMonthQuota() throws {
        let task = try makeTask(quota: 16)
        let completed = try (1 ... 16).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2026, 10, day))
        }

        let mutation = service.makeMutation(input: try makeInput(
            task: task, today: date(2026, 10, 26), completed: completed
        ))

        #expect(mutation.occurrencesToCreate.map(\.scheduledDate) == [try date(2026, 11, 1)])
    }

    @Test func laterMonthReservationDoesNotFulfillPreviousMonth() throws {
        let task = try makeTask(quota: 16)
        let completed = try (1 ... 15).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2026, 10, day))
        }
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 11, 1))
        let mutation = service.makeMutation(input: try makeInput(
            task: task, today: date(2026, 10, 26), completed: completed, scheduled: [reservation]
        ))

        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(try #require(mutation.occurrencesToCreate.first).scheduledDate <= date(2026, 10, 31))
        #expect(mutation.occurrencesToUpdate.isEmpty)
    }

    @Test(arguments: [1, 5])
    func taskMovedToNextMonthStillCountsForItsSourceMonth(day: Int) throws {
        let task = try makeTask(quota: 1)
        let original = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 10, 30), status: .postponed)
        let moved = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 11, day),
                                  originalScheduledDate: original.originalScheduledDate,
                                  sourceOccurrenceId: original.id)
        let input = try makeInput(task: task, today: date(2026, 10, 26), scheduled: [original, moved])

        #expect(service.makeMutation(input: input) == ScheduleMutation())
    }

    @Test func unplaceableMonthEndWorkCarriesForwardAndCountsInNewMonth() throws {
        let task = try makeTask(quota: 1)
        let blocked = try blockedDays(includeNovember: false)
        let initial = try makeInput(task: task, today: date(2026, 10, 26), scheduled: blocked.occurrences,
                                    otherTasks: [blocked.task])

        let mutation = service.makeMutation(input: initial)
        let own = mutation.occurrencesToCreate.filter { $0.taskId == task.id }
        let backlog = try #require(own.first { $0.status == .postponed })
        let successor = try #require(own.first { $0.sourceOccurrenceId == backlog.id })
        #expect(backlog.originalScheduledDate == (try date(2026, 10, 31)))
        #expect(backlog.scheduledDate == (try date(2026, 11, 1)))
        #expect(successor.scheduledDate == (try date(2026, 11, 1)))
        #expect(own.count == 2)

        let refresh = try makeInput(task: task, today: date(2026, 10, 26),
                                    scheduled: blocked.occurrences + mutation.occurrencesToCreate,
                                    otherTasks: [blocked.task])
        #expect(service.makeMutation(input: refresh) == ScheduleMutation())

        var completedOccurrence = successor
        completedOccurrence.status = .completed
        let completion = CompletedTask(taskId: task.id, scheduledTaskId: successor.id,
                                       completedAt: try date(2026, 11, 1))
        let nextWeeks = try makeInput(task: task, today: date(2026, 11, 16), completed: [completion],
                                      scheduled: [backlog, completedOccurrence])
        #expect(service.makeMutation(input: nextWeeks).occurrencesToCreate.isEmpty)
    }

    @Test func backlogCoalescesWithNewMonthQuotaOnFirstRefresh() throws {
        let task = try makeTask(quota: 16)
        let completed = try (1 ... 15).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2026, 10, day))
        }
        let blocked = try blockedDays(includeNovember: false)
        let initial = try makeInput(task: task, today: date(2026, 10, 26), completed: completed,
                                    scheduled: blocked.occurrences, otherTasks: [blocked.task])

        let mutation = service.makeMutation(input: initial)
        let own = mutation.occurrencesToCreate.filter { $0.taskId == task.id }
        let backlog = try #require(own.first { $0.status == .postponed })
        let planned = own.filter { $0.status == .planned }

        #expect(planned.count == 1)
        #expect(planned.first?.sourceOccurrenceId == backlog.id)
        #expect(planned.first?.scheduledDate == (try date(2026, 11, 1)))
        let refreshed = try makeInput(task: task, today: date(2026, 10, 26), completed: completed,
                                      scheduled: blocked.occurrences + mutation.occurrencesToCreate,
                                      otherTasks: [blocked.task])
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test(arguments: [1, 5])
    func carriedWorkUsesExistingNextMonthReservation(day: Int) throws {
        let task = try makeTask(quota: 1)
        let blocked = try blockedDays(includeNovember: false)
        let reservation = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 11, day))
        let scheduled = blocked.occurrences + [reservation]
        let initial = try makeInput(task: task, today: date(2026, 10, 26), scheduled: scheduled,
                                    otherTasks: [blocked.task])

        let mutation = service.makeMutation(input: initial)
        let backlog = try #require(mutation.occurrencesToCreate.first { $0.taskId == task.id })
        let linked = try #require(mutation.occurrencesToUpdate.first { $0.id == reservation.id })
        #expect(backlog.status == .postponed)
        #expect(linked.sourceOccurrenceId == backlog.id)
        #expect(linked.scheduledDate == reservation.scheduledDate)
        #expect(mutation.occurrencesToCreate.filter { $0.taskId == task.id }.count == 1)

        let refreshed = try makeInput(task: task, today: date(2026, 10, 26),
                                      scheduled: blocked.occurrences + [linked] + mutation.occurrencesToCreate,
                                      otherTasks: [blocked.task])
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
    }

    @Test func unavailableCarriedWorkRemainsBacklogWithoutDuplicates() throws {
        let task = try makeTask(quota: 1)
        let blocked = try blockedDays(includeNovember: true)
        let initial = try makeInput(task: task, today: date(2026, 10, 26), scheduled: blocked.occurrences,
                                    otherTasks: [blocked.task])

        let mutation = service.makeMutation(input: initial)
        let backlog = try #require(mutation.occurrencesToCreate.first { $0.taskId == task.id })
        #expect(backlog.status == .postponed)
        #expect(mutation.occurrencesToCreate.filter { $0.taskId == task.id }.count == 1)
        let refreshed = try makeInput(task: task, today: date(2026, 10, 26),
                                      scheduled: blocked.occurrences + mutation.occurrencesToCreate,
                                      otherTasks: [blocked.task])
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())

        let nextWeek = try makeInput(task: task, today: date(2026, 11, 2), scheduled: [backlog])
        let next = service.makeMutation(input: nextWeek)
        #expect(next.occurrencesToCreate.first?.sourceOccurrenceId == backlog.id)
    }

    @Test func monthEndingOnSundayCarriesBacklogIntoNextWeek() throws {
        let task = RoomTask(name: "Task", roomId: UUID(), frequency: .monthly,
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 5, 1))
        let blocker = RoomTask(name: "Blocker", roomId: UUID(), frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: try date(2026, 5, 1))
        let blocked = try (25 ... 31).map { day in
            ScheduledTask(taskId: blocker.id, scheduledDate: try date(2026, 5, day))
        }
        let initial = try makeInput(task: task, today: date(2026, 5, 25), scheduled: blocked, otherTasks: [blocker])

        let first = service.makeMutation(input: initial)
        let backlog = try #require(first.occurrencesToCreate.first { $0.taskId == task.id })
        #expect(backlog.status == .postponed)
        #expect(backlog.scheduledDate == (try date(2026, 6, 1)))
        let refreshed = try makeInput(task: task, today: date(2026, 5, 25), scheduled: blocked + [backlog],
                                      otherTasks: [blocker])
        #expect(service.makeMutation(input: refreshed) == ScheduleMutation())
        let nextWeek = try makeInput(task: task, today: date(2026, 6, 1), scheduled: [backlog])
        #expect(service.makeMutation(input: nextWeek).occurrencesToCreate.first?.sourceOccurrenceId == backlog.id)
    }

    @Test func leapYearMonthBoundaryKeepsQuotasSeparate() throws {
        let task = RoomTask(name: "Task", roomId: UUID(), frequency: .timesPerMonth(8),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2028, 2, 1))
        let completions = try (1 ... 7).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2028, 2, day))
        }
        let input = try makeInput(task: task, today: date(2028, 2, 28), completed: completions)

        let dates = service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate).sorted()

        try #require(dates.count == 2)
        #expect(dates[0] <= (try date(2028, 2, 29)))
        #expect(dates[1] >= (try date(2028, 3, 1)))
    }

    @Test func carriedTaskCompletedEarlyCountsOnlyOnceInOriginalMonth() throws {
        let task = try makeTask(quota: 3)
        let backlog = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 11, 1),
                                    originalScheduledDate: try date(2026, 10, 31), status: .postponed)
        let successor = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 11, 1),
                                      originalScheduledDate: backlog.originalScheduledDate,
                                      status: .completed, sourceOccurrenceId: backlog.id)
        let completions = [
            CompletedTask(taskId: task.id, completedAt: try date(2026, 10, 5)),
            CompletedTask(taskId: task.id, scheduledTaskId: successor.id, completedAt: try date(2026, 10, 26))
        ]
        let input = try makeInput(task: task, today: date(2026, 10, 26), completed: completions,
                                  scheduled: [backlog, successor])

        let mutation = service.makeMutation(input: input)

        #expect(mutation.occurrencesToCreate.count == 1)
        #expect(try #require(mutation.occurrencesToCreate.first).scheduledDate <= date(2026, 10, 31))
    }

    @Test func carriedBacklogAllocatedNextMonthFulfillsBothPeriodsWithoutDuplicate() throws {
        let task = try makeTask(quota: 16)
        let completed = try (1 ... 15).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2026, 10, day))
        }
        let pending = ScheduledTask(taskId: task.id, scheduledDate: try date(2026, 10, 20), status: .postponed)
        let blocked = try blockedDays(includeNovember: false)
        let input = try makeInput(task: task, today: date(2026, 10, 26), completed: completed,
                                  scheduled: [pending] + blocked.occurrences, otherTasks: [blocked.task])

        let mutation = service.makeMutation(input: input)
        let own = mutation.occurrencesToCreate.filter { $0.taskId == task.id }

        #expect(own.count == 1)
        #expect(own.first?.sourceOccurrenceId == pending.id)
        #expect(own.first?.scheduledDate == (try date(2026, 11, 1)))
    }

    @Test func newlyCreatedTaskIsProratedSeparatelyAcrossMonths() throws {
        let task = RoomTask(name: "Task", roomId: UUID(), frequency: .timesPerMonth(16),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 10, 29))
        let input = try makeInput(task: task, today: date(2026, 10, 26))

        let dates = service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate).sorted()

        try #require(dates.count == 3)
        #expect(dates[0] >= (try date(2026, 10, 29)))
        #expect(dates[1] <= (try date(2026, 10, 31)))
        #expect(dates[2] == (try date(2026, 11, 1)))
    }

    @Test func yearBoundaryKeepsQuotasSeparate() throws {
        let task = RoomTask(name: "Task", roomId: UUID(), frequency: .timesPerMonth(6),
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 12, 1))
        let completed = try (1 ... 5).map { day in
            CompletedTask(taskId: task.id, completedAt: try date(2026, 12, day))
        }
        let input = try makeInput(task: task, today: date(2026, 12, 28), completed: completed)

        let dates = service.makeMutation(input: input).occurrencesToCreate.map(\.scheduledDate).sorted()

        try #require(dates.count == 2)
        #expect(dates[0] <= (try date(2026, 12, 31)))
        #expect(dates[1] >= (try date(2027, 1, 1)))
    }

    @Test(arguments: [false, true])
    func swiftDataPersistsCarriedWorkAndItsSuccessorOnce(existingReservation: Bool) throws {
        let container = try ModelContainer(
            for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
            CompletedTaskEntity.self, SkippedTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let room = Room(name: "Kitchen", kind: .kitchen)
        let rooms = SwiftDataRoomRepository(container: container)
        try RoomManager(repository: rooms).save(room)
        let tasks = RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                    roomRepository: rooms)
        let task = RoomTask(name: "Task", roomId: room.id, frequency: .monthly,
                            estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 10, 1))
        let blocker = RoomTask(name: "Blocker", roomId: room.id, frequency: .daily,
                               estimatedDuration: .thirtyMinutes, createdAt: try date(2026, 10, 1))
        try tasks.save(task)
        try tasks.save(blocker)
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        for day in 26 ... 31 {
            try scheduled.save(ScheduledTask(taskId: blocker.id, scheduledDate: date(2026, 10, day)))
        }
        if existingReservation {
            try scheduled.save(ScheduledTask(taskId: task.id, scheduledDate: date(2026, 11, 1)))
        }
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
        let today = try date(2026, 10, 26)

        let first = try coordinator.refresh(today: today, dailyLimit: 30)
        let second = try coordinator.refresh(today: today, dailyLimit: 30)
        let stored = try ModelContext(container).fetch(FetchDescriptor<ScheduledTaskEntity>())
            .filter { $0.taskId == task.id }

        #expect(first.occurrencesToCreate.filter { $0.taskId == task.id }.count == (existingReservation ? 1 : 2))
        #expect(second == ScheduleMutation())
        #expect(stored.count == 2)
        let marker = try #require(stored.first { $0.statusEncoded == ScheduledTaskStatus.postponed.rawValue })
        let successor = stored.first { $0.sourceOccurrenceId == marker.id }
        #expect(successor?.statusEncoded == ScheduledTaskStatus.planned.rawValue)
    }

    private func blockedDays(includeNovember: Bool) throws -> (task: RoomTask, occurrences: [ScheduledTask]) {
        let task = RoomTask(name: "Blocker", roomId: UUID(), frequency: .daily,
                            estimatedDuration: .thirtyMinutes, createdAt: try date(2026, 10, 1))
        var dates = try (26 ... 31).map { try date(2026, 10, $0) }
        if includeNovember { dates.append(try date(2026, 11, 1)) }
        return (task, dates.map { ScheduledTask(taskId: task.id, scheduledDate: $0) })
    }

    private func makeTask(quota: Int) throws -> RoomTask {
        RoomTask(name: "Task", roomId: UUID(), frequency: .timesPerMonth(quota),
                 estimatedDuration: .fifteenMinutes, createdAt: try date(2026, 10, 1))
    }

    private func makeInput(
        task: RoomTask, today: Date, completed: [CompletedTask] = [],
        scheduled: [ScheduledTask] = [], otherTasks: [RoomTask] = []
    ) throws -> SchedulingInput {
        SchedulingInput(tasks: [task] + otherTasks, scheduledTasks: scheduled, completedTasks: completed,
                        skippedTasks: [], today: today, dailyLimit: 30, calendar: calendar)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }
}
