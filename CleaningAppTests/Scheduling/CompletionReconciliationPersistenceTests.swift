import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - CompletionReconciliationPersistenceTests

@Suite(.tags(.home, .rooms, .critical))
@MainActor
struct CompletionReconciliationPersistenceTests {
    @Test func roomsCompletionAndEditPersistWithTheOriginalPlanIntact() throws {
        let fixture = try Fixture()
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: fixture.today)
        try fixture.scheduled.save(occurrence)
        let item = CompletedTask(taskId: fixture.task.id, completedAt: fixture.today)

        try fixture.service.record(item, recordedAt: fixture.now)

        let saved = try #require(try fixture.completions.fetchSingle(for: item.id))
        #expect(saved.scheduledTaskId == occurrence.id)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .completed)
        let yesterday = try #require(fixture.calendar.date(byAdding: .day, value: -1, to: fixture.today))
        try fixture.service.edit(CompletedTask(id: item.id, taskId: fixture.task.id, completedAt: yesterday),
                                 editedAt: fixture.now)

        let edited = try #require(try fixture.completions.fetchSingle(for: item.id))
        #expect(edited.completedAt == yesterday)
        #expect(edited.scheduledTaskId == occurrence.id)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.scheduledDate == fixture.today)
    }

    @Test func failedHistoryInsertRollsBackPlannedOccurrence() throws {
        let fixture = try Fixture()
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: fixture.today)
        try fixture.scheduled.save(occurrence)
        let duplicateID = UUID()
        let existing = CompletedTask(id: duplicateID, taskId: fixture.task.id, completedAt: fixture.today)
        try fixture.completions.save(existing)
        let attempted = CompletedTask(id: duplicateID, taskId: fixture.task.id, completedAt: fixture.today)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateCompletionHistory) {
            try fixture.service.record(attempted, recordedAt: fixture.now)
        }
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try fixture.completions.fetchAll().count == 1)
    }

    @Test func scheduledCompletionRejectsInvalidChainsWithoutWriting() throws {
        let fixture = try Fixture()
        let source = ScheduledTask(taskId: fixture.task.id, scheduledDate: fixture.today, status: .postponed)
        let selected = ScheduledTask(taskId: fixture.task.id, scheduledDate: fixture.today,
                                     sourceOccurrenceId: source.id)
        let other = ScheduledTask(taskId: fixture.task.id, scheduledDate: fixture.today, sourceOccurrenceId: source.id)
        for occurrence in [source, selected, other] { try fixture.scheduled.save(occurrence) }

        #expect(throws: CleaningScheduleCoordinatorError.invalidOccurrenceChain) {
            try fixture.service.complete(scheduledTaskId: selected.id, completedAt: fixture.today,
                                         recordedAt: fixture.now)
        }

        #expect(try fixture.scheduled.fetchSingle(for: selected.id)?.status == .planned)
        #expect(try fixture.completions.fetchAll().isEmpty)
    }

    @Test func historyOnlyUndoIsPersisted() throws {
        let fixture = try Fixture()
        let completion = CompletedTask(taskId: fixture.task.id, completedAt: fixture.today)
        try fixture.service.record(completion, recordedAt: fixture.now)

        try fixture.service.undo(id: completion.id, historyOnlyCompletionID: completion.id,
                                 undoneAt: fixture.now, dailyLimit: 30)

        #expect(try fixture.completions.fetchSingle(for: completion.id)?.id == nil)
        #expect(try fixture.scheduled.fetchAll().isEmpty)
    }

    @MainActor
    private struct Fixture {
        let calendar: Calendar
        let today: Date
        let now: Date
        let task: RoomTask
        let scheduled: ScheduledTaskManager
        let completions: CompletedTaskManager
        let service: CompletionReconciliationCoordinator

        init() throws {
            let container = try ModelContainer(
                for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self, CompletedTaskEntity.self,
                SkippedTaskEntity.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let now = Date()
            let today = calendar.startOfDay(for: now)
            let roomRepository = SwiftDataRoomRepository(container: container)
            let rooms = RoomManager(repository: roomRepository)
            let tasks = RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                        roomRepository: roomRepository)
            let room = Room(name: "Kitchen", kind: .kitchen)
            let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                                estimatedDuration: .fifteenMinutes)
            let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
            let completions = CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container))
            try rooms.save(room)
            try tasks.save(task)
            self.calendar = calendar
            self.today = today
            self.now = now
            self.task = task
            self.scheduled = scheduled
            self.completions = completions
            service = CompletionReconciliationCoordinator(
                roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completions,
                skippedTaskManager: SkippedTaskManager(
                    repository: SwiftDataSkippedTaskRepository(container: container)
                ),
                completionTransaction: CompletionTransactionManager(
                    repository: SwiftDataCompletionTransactionRepository(container: container)
                ),
                calendar: calendar
            )
        }
    }
}
