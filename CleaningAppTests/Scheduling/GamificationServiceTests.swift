import Foundation
import Testing
@testable import CleaningApp

// MARK: - GamificationServiceTests

@Suite(.tags(.home))
@MainActor
struct GamificationServiceTests {
    @Test func statsUseLocalDaysAndKeepTheLifetimeRecordOutsideTheHeatmap() throws {
        let calendar = try warsawCalendar()
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let now = try #require(calendar.date(byAdding: .hour, value: 12, to: monday))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
        let completions = try [0, -1, -1, -2, -95, -96, -97, -98, 1].map { offset in
            CompletedTask(taskId: task.id, completedAt: try date(offset, from: monday, calendar: calendar))
        }
        let planned = ScheduledTask(taskId: task.id, scheduledDate: try date(1, from: monday, calendar: calendar))
        let postponed = ScheduledTask(taskId: task.id, scheduledDate: monday, status: .postponed)
        let schedule = try ScheduleReadService.makeSnapshot(input: .init(
            today: now, calendar: calendar, rooms: [room], tasks: [task],
            occurrences: [planned, postponed], completions: completions
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: schedule, now: now, calendar: calendar
        )

        #expect(stats.currentStreak == 3)
        #expect(stats.longestStreak == 4)
        #expect(stats.activeStreak?.dates.lowerBound == (try date(-2, from: monday, calendar: calendar)))
        #expect(stats.activeStreak?.dates.upperBound == monday)
        #expect(stats.activeStreak?.completed == 4)
        #expect(stats.recordStreak?.dates.lowerBound == (try date(-98, from: monday, calendar: calendar)))
        #expect(stats.recordStreak?.dates.upperBound == (try date(-95, from: monday, calendar: calendar)))
        #expect(stats.recordStreak?.completed == 4)
        #expect(stats.tasksThisWeek == 0)
        #expect(stats.totalTasksThisWeek == 1)
        #expect(stats.remainingTasksThisWeek == 1)
        #expect(stats.week.count == 7)
        #expect(stats.week.first?.date == monday)
        #expect(stats.week.last?.date == (try date(6, from: monday, calendar: calendar)))
        #expect(stats.week.map(\.completed) == [0, 0, 0, 0, 0, 0, 0])
        #expect(stats.week.map(\.remaining) == [0, 1, 0, 0, 0, 0, 0])
        #expect(stats.activityData.count == 78)
        #expect(stats.activityData.keys.min() == (try date(-77, from: monday, calendar: calendar)))
        #expect(stats.activityData.keys.max() == monday)
        #expect(stats.activityData[try date(-1, from: monday, calendar: calendar)] == 2)
        #expect(stats.activityData[try date(-3, from: monday, calendar: calendar)] == 0)
        #expect(stats.activityData[try date(-95, from: monday, calendar: calendar)] == nil)
        #expect(stats.month.completed == 4)
        #expect(stats.month.activeDays == 3)
        #expect(stats.month.buckets.map(\.completed).suffix(4) == [0, 1, 2, 1])
        #expect(stats.year.completed == 4)
        #expect(stats.year.buckets.map(\.completed) == [0, 0, 4])
        #expect(stats.mostCompletedTasks.first?.completed == 8)
    }

    @Test func weeklyProgressCountsScheduledWorkAndTracksSkippedSeparately() throws {
        let calendar = try warsawCalendar()
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let today = try date(2, from: monday, calendar: calendar)
        let tomorrow = try date(3, from: monday, calendar: calendar)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
        let completed = ScheduledTask(taskId: task.id, scheduledDate: monday, status: .completed)
        let skipped = ScheduledTask(taskId: task.id, scheduledDate: today, status: .skipped)
        let postponed = ScheduledTask(taskId: task.id, scheduledDate: today, status: .postponed)
        let successor = ScheduledTask(taskId: task.id, scheduledDate: tomorrow, sourceOccurrenceId: postponed.id)
        let planned = ScheduledTask(taskId: task.id, scheduledDate: tomorrow)
        let completions = [
            CompletedTask(taskId: task.id, scheduledTaskId: completed.id, completedAt: today),
            CompletedTask(taskId: task.id, completedAt: today)
        ]
        let schedule = try ScheduleReadService.makeSnapshot(input: .init(
            today: today, calendar: calendar, rooms: [room], tasks: [task],
            occurrences: [completed, skipped, postponed, successor, planned], completions: completions
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: schedule, now: today, calendar: calendar
        )

        #expect(stats.tasksThisWeek == 1)
        #expect(stats.remainingTasksThisWeek == 2)
        #expect(stats.skippedTasksThisWeek == 1)
        #expect(stats.totalTasksThisWeek == 4)
        #expect(stats.week[2].completed == 1)
        #expect(stats.week[2].skipped == 1)
        #expect(stats.week[2].total == 2)
        #expect(stats.activityData[today] == 2)
    }

    @Test func manualCompletionDoesNotHideSkippedWorkInWeeklyProgress() throws {
        let calendar = try warsawCalendar()
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
        let skipped = ScheduledTask(taskId: task.id, scheduledDate: today, status: .skipped)
        let completions = [CompletedTask(taskId: task.id, completedAt: today)]
        let schedule = try ScheduleReadService.makeSnapshot(input: .init(
            today: today, calendar: calendar, rooms: [room], tasks: [task],
            occurrences: [skipped], completions: completions
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: schedule, now: today, calendar: calendar
        )

        #expect(stats.tasksThisWeek == 0)
        #expect(stats.remainingTasksThisWeek == 0)
        #expect(stats.skippedTasksThisWeek == 1)
        #expect(stats.totalTasksThisWeek == 1)
        #expect(stats.activityData[today] == 1)
    }

    @Test func weeklyChartsSeparateBothWeeksAndKeepRoomIdentityAcrossDaylightSaving() throws {
        let calendar = try warsawCalendar()
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let now = try date(2, from: monday, calendar: calendar)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let secondRoom = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
        let deletedRoomID = UUID()
        let deletedTaskID = UUID()
        let completions = [
            CompletedTask(taskId: task.id, roomId: room.id, roomName: "Old name", completedAt: monday),
            CompletedTask(taskId: task.id, completedAt: now),
            CompletedTask(taskId: UUID(), roomId: secondRoom.id, completedAt: now),
            CompletedTask(taskId: deletedTaskID, roomId: deletedRoomID, roomName: "Porch", completedAt: now),
            CompletedTask(taskId: deletedTaskID, completedAt: now),
            CompletedTask(taskId: task.id, completedAt: try date(-1, from: monday, calendar: calendar)),
            CompletedTask(taskId: deletedTaskID, roomId: deletedRoomID, roomName: "Porch",
                          completedAt: try date(-7, from: monday, calendar: calendar)),
            CompletedTask(taskId: task.id, completedAt: try date(-8, from: monday, calendar: calendar)),
            CompletedTask(taskId: task.id, completedAt: now.addingTimeInterval(3600))
        ]
        let schedule = try ScheduleReadService.makeSnapshot(input: .init(
            today: now, calendar: calendar, rooms: [room, secondRoom], tasks: [task],
            occurrences: [], completions: completions
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: schedule, now: now, calendar: calendar
        )

        let thisWeek = stats.thisWeekCompletions
        #expect(thisWeek.rooms.map(\.id.roomID) == [room.id, nil, secondRoom.id, deletedRoomID])
        #expect(thisWeek.rooms.map(\.name) == ["Kitchen", nil, "Kitchen", "Porch"])
        #expect(thisWeek.rooms.map(\.completed) == [2, 1, 1, 1])
        #expect(thisWeek.days.map(\.completed) == [1, 0, 4, 0, 0, 0, 0])
        let lastWeek = stats.lastWeekCompletions
        #expect(lastWeek.rooms.map(\.name) == ["Kitchen", "Porch"])
        #expect(lastWeek.rooms.map(\.completed) == [1, 1])
        #expect(lastWeek.days.map(\.completed) == [1, 0, 0, 0, 0, 0, 1])
        #expect(lastWeek.days.first?.date == (try date(-7, from: monday, calendar: calendar)))
        #expect(stats.tasksThisWeek == 0)
    }

    @Test func periodTotalsAndTaskRankingsUseHistoryAcrossTheNewYear() throws {
        let calendar = try warsawCalendar()
        let january = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let december = try date(-1, from: january, calendar: calendar)
        let november = try date(-32, from: january, calendar: calendar)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let currentTask = RoomTask(name: "Wipe counters", roomId: room.id, frequency: .daily,
                                   estimatedDuration: .fiveMinutes)
        let deletedTask = UUID()
        let completions = [
            CompletedTask(taskId: currentTask.id, taskName: "Old name", completedAt: november),
            CompletedTask(taskId: deletedTask, taskName: "Wipe counters", completedAt: december),
            CompletedTask(taskId: currentTask.id, completedAt: january),
            CompletedTask(taskId: deletedTask, completedAt: december)
        ]
        let snapshot = try ScheduleReadService.makeSnapshot(input: .init(
            today: january, calendar: calendar, rooms: [room], tasks: [currentTask], occurrences: [], completions: []
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: snapshot, now: january, calendar: calendar
        )

        #expect(stats.month.completed == 1)
        #expect(stats.year.completed == 1)
        #expect(stats.year.buckets.map(\.date) == [january])
        #expect(stats.mostCompletedTasks.map(\.id) == [currentTask.id, deletedTask])
        #expect(stats.mostCompletedTasks.map(\.name) == ["Wipe counters", "Wipe counters"])
        #expect(stats.mostCompletedTasks.map(\.completed) == [2, 2])
        #expect(stats.mostCompletedTasks.map(\.lastCompletedAt) == [january, december])
    }

    @Test func streakSurvivesAnUnfinishedDayAndResetsAfterAMissedDay() throws {
        let calendar = try warsawCalendar()
        let sunday = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        let history = [CompletedTask(taskId: UUID(), completedAt: sunday)]

        for (elapsedDays, expectedStreak) in [(1, 1), (2, 0)] {
            let now = try date(elapsedDays, from: sunday, calendar: calendar)
            let schedule = try ScheduleReadService.makeSnapshot(input: .init(
                today: now, calendar: calendar, rooms: [], tasks: [], occurrences: [], completions: history
            ))
            let stats = GamificationService.makeStats(
                completions: history, schedule: schedule, now: now, calendar: calendar
            )

            #expect(stats.currentStreak == expectedStreak)
            #expect(stats.longestStreak == 1)
            #expect(stats.activeStreak?.dates == (expectedStreak > 0 ? sunday ... sunday : nil))
            #expect(stats.recordStreak?.dates == sunday ... sunday)
            #expect(stats.tasksThisWeek == 0)
            #expect(stats.totalTasksThisWeek == 0)
        }
    }

    @Test func equalLengthStreaksKeepTheFirstRecordAndTheLatestActiveStreak() throws {
        let calendar = try warsawCalendar()
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let days = try [-5, -4, -1, -1, 0].map { try date($0, from: today, calendar: calendar) }
        let completions = days.map { CompletedTask(taskId: UUID(), completedAt: $0) }
        let schedule = try ScheduleReadService.makeSnapshot(input: .init(
            today: today, calendar: calendar, rooms: [], tasks: [], occurrences: [], completions: completions
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: schedule, now: today, calendar: calendar
        )

        #expect(stats.recordStreak?.dates == days[0] ... days[1])
        #expect(stats.recordStreak?.completed == 2)
        #expect(stats.activeStreak?.dates == days[2] ... today)
        #expect(stats.activeStreak?.completed == 3)
    }

    @Test func taskRankingsBreakTiesByIDAndKeepOnlyTheTopThree() throws {
        let calendar = try warsawCalendar()
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30)))
        let ids = try (1 ... 4).map { index in
            try #require(UUID(uuidString: "00000000-0000-0000-0000-00000000000\(index)"))
        }
        let completions = ids.reversed().map {
            CompletedTask(taskId: $0, taskName: "Task \($0.uuidString)", completedAt: today)
        }
        let schedule = try ScheduleReadService.makeSnapshot(input: .init(
            today: today, calendar: calendar, rooms: [], tasks: [], occurrences: [], completions: completions
        ))

        let stats = GamificationService.makeStats(
            completions: completions, schedule: schedule, now: today, calendar: calendar
        )

        #expect(stats.mostCompletedTasks.map(\.id) == Array(ids.prefix(3)))
        #expect(stats.mostCompletedTasks.first?.name == "Task \(ids[0].uuidString)")
    }

    private func warsawCalendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
        return calendar
    }

    private func date(_ offset: Int, from date: Date, calendar: Calendar) throws -> Date {
        try #require(calendar.date(byAdding: .day, value: offset, to: date))
    }
}
