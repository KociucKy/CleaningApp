import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - ScheduleChainUndoTests

@Suite(.tags(.home, .critical))
@MainActor
struct ScheduleChainUndoTests {
    @Test func undoSkip_cancelsEntireUnfinishedSuccessorChain() throws {
        let fixture = try Fixture()
        let middle = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                   status: .postponed, sourceOccurrenceId: fixture.original.id)
        let latest = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                   sourceOccurrenceId: middle.id)
        try fixture.scheduled.save(middle)
        try fixture.scheduled.save(latest)

        try fixture.coordinator.undoSkip(scheduledTaskId: fixture.original.id, restoredAt: fixture.date)

        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSingle(for: middle.id)?.status == .cancelled)
        #expect(try fixture.scheduled.fetchSingle(for: latest.id)?.status == .cancelled)
        #expect(try fixture.skipped.fetchAll().isEmpty)
    }

    @Test func undoSkip_rejectsAlreadyCompletedSuccessor() throws {
        let fixture = try Fixture()
        let successor = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                      status: .completed, sourceOccurrenceId: fixture.original.id)
        try fixture.scheduled.save(successor)

        #expect(throws: CleaningScheduleCoordinatorError.skipSuccessorAlreadyHandled) {
            try fixture.coordinator.undoSkip(scheduledTaskId: fixture.original.id, restoredAt: fixture.date)
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .skipped)
        #expect(try fixture.scheduled.fetchSingle(for: successor.id)?.status == .completed)
        #expect(try fixture.skipped.fetchAll().count == 1)
    }

    @Test(arguments: [ScheduledTaskStatus.completed, .skipped])
    func undoSkip_rejectsHandledDescendantWithoutChangingChain(status: ScheduledTaskStatus) throws {
        let fixture = try Fixture()
        let middle = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                   status: .postponed, sourceOccurrenceId: fixture.original.id)
        let descendant = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                       status: status, sourceOccurrenceId: middle.id)
        try fixture.scheduled.save(middle)
        try fixture.scheduled.save(descendant)
        if status == .skipped {
            try fixture.skipped.save(SkippedTask(taskId: descendant.taskId, scheduledTaskId: descendant.id,
                                                 originalDate: descendant.originalScheduledDate))
        }
        let occurrencesBefore = try fixture.scheduled.fetchAll()
        let historyBefore = try fixture.skipped.fetchAll()

        #expect(throws: CleaningScheduleCoordinatorError.skipSuccessorAlreadyHandled) {
            try fixture.coordinator.undoSkip(scheduledTaskId: fixture.original.id, restoredAt: fixture.date)
        }

        #expect(try fixture.scheduled.fetchAll() == occurrencesBefore)
        let historyAfter = try fixture.skipped.fetchAll()
        #expect(historyAfter.map(\.id) == historyBefore.map(\.id))
        #expect(historyAfter.map(\.scheduledTaskId) == historyBefore.map(\.scheduledTaskId))
        #expect(historyAfter.map(\.originalDate) == historyBefore.map(\.originalDate))
    }

    @Test func undoSkip_rejectsBranchedChainWithoutChangingData() throws {
        let fixture = try Fixture()
        let first = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                  sourceOccurrenceId: fixture.original.id)
        let second = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.date,
                                   sourceOccurrenceId: fixture.original.id)
        try fixture.scheduled.save(first)
        try fixture.scheduled.save(second)
        let occurrencesBefore = try fixture.scheduled.fetchAll()
        let historyBefore = try fixture.skipped.fetchAll()

        #expect(throws: CleaningScheduleCoordinatorError.invalidOccurrenceChain) {
            try fixture.coordinator.undoSkip(scheduledTaskId: fixture.original.id, restoredAt: fixture.date)
        }

        #expect(try fixture.scheduled.fetchAll() == occurrencesBefore)
        let historyAfter = try fixture.skipped.fetchAll()
        #expect(historyAfter.map(\.id) == historyBefore.map(\.id))
        #expect(historyAfter.map(\.scheduledTaskId) == historyBefore.map(\.scheduledTaskId))
        #expect(historyAfter.map(\.originalDate) == historyBefore.map(\.originalDate))
    }

    @Test func batchFailureDoesNotPartiallyUpdateMockStore() throws {
        let manager = ScheduledTaskManager(repository: MockScheduledTaskRepository())
        var existing = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try manager.save(existing)
        existing.status = .postponed
        let missing = ScheduledTask(taskId: UUID(), scheduledDate: Date())

        #expect(throws: (any Error).self) {
            try manager.apply(ScheduleMutation(occurrencesToUpdate: [existing, missing]))
        }
        #expect(try manager.fetchSingle(for: existing.id)?.status == .planned)
    }

    @Test func batchFailureRollsBackSwiftDataUpdates() throws {
        let container = try ModelContainer(
            for: ScheduledTaskEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let manager = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        var existing = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try manager.save(existing)
        existing.status = .postponed
        let missing = ScheduledTask(taskId: UUID(), scheduledDate: Date())

        #expect(throws: (any Error).self) {
            try manager.apply(ScheduleMutation(occurrencesToUpdate: [existing, missing]))
        }
        #expect(try manager.fetchSingle(for: existing.id)?.status == .planned)
    }

    @MainActor
    private struct Fixture {
        let date: Date
        let original: ScheduledTask
        let scheduled: ScheduledTaskManager
        let skipped: SkippedTaskManager
        let coordinator: CleaningScheduleCoordinator

        init() throws {
            let date = Date()
            self.date = date
            let original = ScheduledTask(taskId: UUID(), scheduledDate: date, status: .skipped)
            let scheduledRepository = MockScheduledTaskRepository()
            let scheduled = ScheduledTaskManager(repository: scheduledRepository)
            let skippedRepository = MockSkippedTaskRepository()
            skippedRepository.items = []
            let skipped = SkippedTaskManager(repository: skippedRepository)
            try scheduled.save(original)
            try skipped.save(SkippedTask(taskId: original.taskId, scheduledTaskId: original.id,
                                         originalDate: date, skippedAt: date))
            self.original = original
            self.scheduled = scheduled
            self.skipped = skipped
            coordinator = CleaningScheduleCoordinator(
                roomTaskManager: RoomTaskManager(taskRepository: MockRoomTaskRepository(items: []),
                                                 roomRepository: MockRoomRepository(items: [])),
                scheduledRepository: scheduledRepository,
                completedRepository: MockCompletedTaskRepository(items: []),
                skippedRepository: skippedRepository
            )
        }
    }
}
