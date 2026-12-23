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
        #expect(stats.tasksThisWeek == 1)
        #expect(stats.totalTasksThisWeek == 2)
        #expect(stats.activityData.count == 78)
        #expect(stats.activityData.keys.min() == (try date(-77, from: monday, calendar: calendar)))
        #expect(stats.activityData.keys.max() == monday)
        #expect(stats.activityData[try date(-1, from: monday, calendar: calendar)] == 2)
        #expect(stats.activityData[try date(-3, from: monday, calendar: calendar)] == 0)
        #expect(stats.activityData[try date(-95, from: monday, calendar: calendar)] == nil)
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
            #expect(stats.tasksThisWeek == 0)
            #expect(stats.totalTasksThisWeek == 0)
        }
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
