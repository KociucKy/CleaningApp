import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - SkipTransactionRepositoryTests

@Suite(.tags(.home, .critical))
@MainActor
struct SkipTransactionRepositoryTests {
    @Test(arguments: [false, true])
    func skipAndUndoCommitOccurrenceAndHistoryTogether(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        try fixture.transaction.apply(schedule: fixture.skipMutation, history: .insert(fixture.history))
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .skipped)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.successor.id)?.status == .planned)
        #expect(try fixture.skipped.fetchAll().map(\.id) == [fixture.history.id])
        try fixture.verifyPersisted(status: .skipped, successorStatus: .planned, historyExists: true)

        try fixture.transaction.apply(schedule: fixture.undoMutation, history: .delete(fixture.history))
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.successor.id)?.status == .cancelled)
        #expect(try fixture.skipped.fetchAll().isEmpty)
        try fixture.verifyPersisted(status: .planned, successorStatus: .cancelled, historyExists: false)
    }

    @Test(arguments: [false, true])
    func failedOccurrenceUpdateRollsBackInsertedHistory(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let missing = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.original.scheduledDate)
        let mutation = ScheduleMutation(
            occurrencesToCreate: [fixture.successor],
            occurrencesToUpdate: [fixture.skippedOriginal, missing]
        )

        #expect(throws: (any Error).self) {
            try fixture.transaction.apply(schedule: mutation, history: .insert(fixture.history))
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.successor.id) == nil)
        #expect(try fixture.skipped.fetchAll().isEmpty)
        try fixture.verifyPersisted(status: .planned, successorStatus: nil, historyExists: false)
    }

    @Test(arguments: [false, true])
    func failedSuccessorInsertionRollsBackOccurrenceAndHistory(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let duplicate = ScheduledTask(
            id: fixture.original.id, taskId: fixture.original.taskId, scheduledDate: fixture.original.scheduledDate
        )
        let mutation = ScheduleMutation(
            occurrencesToCreate: [duplicate], occurrencesToUpdate: [fixture.skippedOriginal]
        )

        #expect(throws: (any Error).self) {
            try fixture.transaction.apply(schedule: mutation, history: .insert(fixture.history))
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.skipped.fetchAll().isEmpty)
        try fixture.verifyPersisted(status: .planned, successorStatus: nil, historyExists: false)
    }

    @Test(arguments: [false, true])
    func duplicateOccurrenceUpdatesAreRejected(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let mutation = ScheduleMutation(occurrencesToUpdate: [fixture.skippedOriginal, fixture.skippedOriginal])

        #expect(throws: CleaningScheduleCoordinatorError.inconsistentSkipHistory) {
            try fixture.transaction.apply(schedule: mutation, history: .insert(fixture.history))
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.skipped.fetchAll().isEmpty)
    }

    @Test(arguments: [false, true])
    func failedUndoKeepsTheEntireSkipAndHistory(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        try fixture.transaction.apply(schedule: fixture.skipMutation, history: .insert(fixture.history))
        let missing = ScheduledTask(taskId: fixture.original.taskId, scheduledDate: fixture.original.scheduledDate)
        let mutation = ScheduleMutation(occurrencesToUpdate: [fixture.original, missing])

        #expect(throws: (any Error).self) {
            try fixture.transaction.apply(schedule: mutation, history: .delete(fixture.history))
        }
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .skipped)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.successor.id)?.status == .planned)
        #expect(try fixture.skipped.fetchAll().map(\.id) == [fixture.history.id])
        try fixture.verifyPersisted(status: .skipped, successorStatus: .planned, historyExists: true)
    }

    @Test func swiftDataTransactionPreservesUnrelatedPendingChanges() throws {
        let fixture = try Fixture(useSwiftData: true)
        let container = try #require(fixture.container)
        let context = container.mainContext
        let pendingRoom = RoomEntity(name: "Unsaved", icon: "Kitchen")
        context.insert(pendingRoom)
        #expect(context.hasChanges)

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try fixture.transaction.apply(schedule: fixture.skipMutation, history: .insert(fixture.history))
        }
        #expect(context.hasChanges)
        let roomID = pendingRoom.id
        let rooms = try context.fetch(FetchDescriptor<RoomEntity>(predicate: #Predicate { $0.id == roomID }))
        #expect(rooms.count == 1)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.original.id)?.status == .planned)
        #expect(try fixture.skipped.fetchAll().isEmpty)
        context.rollback()
    }

    @Test func integrityAnalyzerDetectsInconsistentLinkedHistoryWithoutGuessingAboutOrphans() {
        let date = Date()
        let taskID = UUID()
        let missing = ScheduledTask(taskId: taskID, scheduledDate: date, status: .skipped)
        let stale = ScheduledTask(taskId: taskID, scheduledDate: date)
        let duplicated = ScheduledTask(taskId: taskID, scheduledDate: date, status: .skipped)
        let mismatched = ScheduledTask(taskId: taskID, scheduledDate: date, status: .skipped)
        let wrongDate = ScheduledTask(taskId: taskID, scheduledDate: date, status: .skipped)
        let valid = ScheduledTask(taskId: taskID, scheduledDate: date, status: .skipped)
        let staleHistory = SkippedTask(taskId: taskID, scheduledTaskId: stale.id, originalDate: date)
        let duplicateHistory = SkippedTask(taskId: taskID, scheduledTaskId: duplicated.id, originalDate: date)
        let anotherDuplicate = SkippedTask(taskId: taskID, scheduledTaskId: duplicated.id, originalDate: date)
        let validHistory = SkippedTask(taskId: taskID, scheduledTaskId: valid.id, originalDate: date)
        let wrongTask = SkippedTask(taskId: UUID(), scheduledTaskId: mismatched.id, originalDate: date)
        let wrongOriginalDate = SkippedTask(
            taskId: taskID, scheduledTaskId: wrongDate.id, originalDate: date.addingTimeInterval(-86_400)
        )
        let orphan = SkippedTask(taskId: taskID, scheduledTaskId: UUID(), originalDate: date)

        let result = SkipHistoryIntegrityAnalyzer().inconsistentOccurrenceIDs(
            occurrences: [missing, stale, duplicated, mismatched, wrongDate, valid],
            history: [
                staleHistory, duplicateHistory, anotherDuplicate, validHistory, wrongTask, wrongOriginalDate, orphan
            ]
        )

        #expect(result == [missing.id, stale.id, duplicated.id, mismatched.id, wrongDate.id])
        let missingOccurrences = SkipHistoryIntegrityAnalyzer().historyIDsWithMissingOccurrences(
            occurrences: [missing, stale, duplicated, mismatched, wrongDate, valid],
            history: [
                staleHistory, duplicateHistory, anotherDuplicate, validHistory, wrongTask, wrongOriginalDate, orphan
            ]
        )
        #expect(missingOccurrences == [orphan.id])
    }

    @MainActor
    private struct Fixture {
        let container: ModelContainer?
        let scheduled: ScheduledTaskManager
        let skipped: SkippedTaskManager
        let transaction: any SkipTransactionRepository
        let original: ScheduledTask
        let successor: ScheduledTask
        let history: SkippedTask

        var skippedOriginal: ScheduledTask {
            var result = original
            result.status = .skipped
            return result
        }

        var skipMutation: ScheduleMutation {
            ScheduleMutation(occurrencesToCreate: [successor], occurrencesToUpdate: [skippedOriginal])
        }

        var undoMutation: ScheduleMutation {
            var cancelled = successor
            cancelled.status = .cancelled
            return ScheduleMutation(occurrencesToUpdate: [original, cancelled])
        }

        init(useSwiftData: Bool) throws {
            let date = Date()
            let original = ScheduledTask(taskId: UUID(), scheduledDate: date)
            let successor = ScheduledTask(taskId: original.taskId, scheduledDate: date, sourceOccurrenceId: original.id)
            let history = SkippedTask(taskId: original.taskId, scheduledTaskId: original.id, originalDate: date)
            if useSwiftData {
                let container = try ModelContainer(
                    for: RoomEntity.self, ScheduledTaskEntity.self, SkippedTaskEntity.self,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true)
                )
                self.container = container
                scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
                skipped = SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container))
                transaction = SwiftDataSkipTransactionRepository(container: container)
            } else {
                let scheduledRepository = MockScheduledTaskRepository()
                let skippedRepository = MockSkippedTaskRepository()
                skippedRepository.items = []
                container = nil
                scheduled = ScheduledTaskManager(repository: scheduledRepository)
                skipped = SkippedTaskManager(repository: skippedRepository)
                transaction = MockSkipTransactionRepository(
                    scheduledRepository: scheduledRepository, skippedRepository: skippedRepository
                )
            }
            self.original = original
            self.successor = successor
            self.history = history
            try scheduled.save(original)
        }

        func verifyPersisted(
            status: ScheduledTaskStatus, successorStatus: ScheduledTaskStatus?, historyExists: Bool
        ) throws {
            guard let container else { return }
            let context = ModelContext(container)
            let originalID = original.id
            let successorID = successor.id
            let historyID = history.id
            let originals = try context.fetch(FetchDescriptor<ScheduledTaskEntity>(
                predicate: #Predicate { $0.id == originalID }
            ))
            let successors = try context.fetch(FetchDescriptor<ScheduledTaskEntity>(
                predicate: #Predicate { $0.id == successorID }
            ))
            let histories = try context.fetch(FetchDescriptor<SkippedTaskEntity>(
                predicate: #Predicate { $0.id == historyID }
            ))
            #expect(originals.first?.statusEncoded == status.rawValue)
            #expect(successors.first?.statusEncoded == successorStatus?.rawValue)
            #expect(!histories.isEmpty == historyExists)
        }
    }
}
