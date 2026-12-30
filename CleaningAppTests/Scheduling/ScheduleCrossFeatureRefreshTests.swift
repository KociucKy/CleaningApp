import Foundation
import Observation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - ScheduleCrossFeatureRefreshTests

@Suite(.tags(.home, .critical))
@MainActor
struct ScheduleCrossFeatureRefreshTests {
    @Test func completionEditsAndTaskChangesRefreshTheExistingPresenter() throws {
        let preview = DevPreview(
            roomRepository: MockRoomRepository(items: []),
            taskRepository: MockRoomTaskRepository(items: [])
        )
        let interactor = CoreInteractor(container: preview.container)
        let today = Date()
        let room = Room(name: "Kitchen", kind: .kitchen)
        var task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fiveMinutes)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: Calendar.current.startOfDay(for: today))
        try preview.roomManager.save(room)
        try preview.roomTaskManager.save(task)
        try preview.scheduledTaskManager.save(occurrence)
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        let home = HomeViewPresenter(interactor: interactor, router: TestRouter())
        presenter.fetchSchedule(today: today)
        home.refreshToday(today: today)
        let day = presenter.currentWeekday
        #expect(presenter.tasks(for: day).first { $0.id == occurrence.id }?.status == .planned)

        let completion = CompletedTask(taskId: task.id, completedAt: today)
        let previousRevision = presenter.scheduleRevision
        try interactor.saveCompletedTask(completion)
        #expect(presenter.scheduleRevision != previousRevision)
        presenter.refreshIfChanged(today: today)
        home.refreshIfScheduleChanged(today: today)
        #expect(presenter.tasks(for: day).first { $0.id == occurrence.id }?.status == .completed)
        #expect(home.todayScheduledTaskRows.first { $0.id == occurrence.id }?.isCompleted == true)
        #expect(home.completedTaskCount == 1)

        let edited = CompletedTask(id: completion.id, taskId: task.id,
                                   completedAt: Calendar.current.startOfDay(for: today))
        try interactor.updateCompletedTask(edited)
        presenter.refreshIfChanged(today: today)
        #expect(presenter.tasks(for: day).first { $0.id == occurrence.id }?.scheduledDate == edited.completedAt)

        task.name = "Clean counters"
        try interactor.updateRoomTask(task)
        presenter.refreshIfChanged(today: today)
        #expect(presenter.tasks(for: day).first { $0.id == occurrence.id }?.name == task.name)

        try interactor.deleteCompletedTask(edited)
        presenter.refreshIfChanged(today: today)
        home.refreshIfScheduleChanged(today: today)
        #expect(presenter.tasks(for: day).first { $0.id == occurrence.id }?.status == .planned)
        #expect(home.todayScheduledTaskRows.first { $0.id == occurrence.id }?.isCompleted == false)
        #expect(home.completedTaskCount == 0)
    }

    @Test func homePromptsForSetupUntilARoomHasATask() throws {
        let preview = DevPreview(
            roomRepository: MockRoomRepository(items: []),
            taskRepository: MockRoomTaskRepository(items: [])
        )
        let interactor = CoreInteractor(container: preview.container)
        let home = HomeViewPresenter(interactor: interactor, router: TestRouter())
        let now = Date()

        #expect(home.emptyState == nil)
        home.refreshToday(today: now)
        #expect(home.emptyState == .needsSetup)

        let room = Room(name: "Kitchen", kind: .kitchen)
        try interactor.saveRoom(room)
        home.refreshIfScheduleChanged(today: now)
        #expect(home.emptyState == .needsSetup)

        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily, estimatedDuration: .fiveMinutes)
        try interactor.saveRoomTask(task)
        home.refreshIfScheduleChanged(today: now)
        #expect(home.emptyState == nil)
        #expect(home.todayScheduledTaskRows.map(\.name) == [task.name])

        try interactor.deleteRoomTask(task)
        home.refreshIfScheduleChanged(today: now)
        #expect(home.emptyState == .needsSetup)
    }

    @Test func observesSuccessfulTransactionsAndIgnoresFailuresAndNoOpLimit() throws {
        let container = Dependencies(config: .mock).dependencyContainer
        let interactor = CoreInteractor(container: container)
        let presenter = SchedulePresenter(interactor: interactor, router: TestRouter())
        let observation = ObservationFlag()
        withObservationTracking {
            _ = presenter.scheduleRevision
        } onChange: {
            MainActor.assumeIsolated { observation.changed = true }
        }

        let room = Room(name: "Room", kind: .kitchen)
        try interactor.saveRoom(room)
        #expect(observation.changed)
        let revision = presenter.scheduleRevision
        let limit = try interactor.dailyScheduleLimit()
        _ = try interactor.updateDailyScheduleLimit(limit)
        #expect(presenter.scheduleRevision == revision)
        #expect(throws: CleaningScheduleCoordinatorError.completedTaskHistoryNotFound) {
            try interactor.updateCompletedTask(CompletedTask(taskId: UUID(), completedAt: Date()))
        }
        #expect(presenter.scheduleRevision == revision)

        _ = try interactor.updateDailyScheduleLimit(limit == 5 ? 10 : 5)
        #expect(presenter.scheduleRevision != revision)
    }

    @Test(arguments: [false, true])
    func transactionSignalsOnlyAfterSuccessfulCommit(useSwiftData: Bool) throws {
        let changes = ScheduleChangeTracker()
        let repository: any CompletionTransactionRepository
        if useSwiftData {
            let container = try ModelContainer(for: ScheduledTaskEntity.self, CompletedTaskEntity.self,
                                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            repository = SwiftDataCompletionTransactionRepository(container: container)
        } else {
            repository = MockCompletionTransactionRepository(
                scheduledRepository: MockScheduledTaskRepository(),
                completedRepository: MockCompletedTaskRepository(items: [])
            )
        }
        let transaction = CompletionTransactionManager(repository: repository, changes: changes)
        let completion = CompletedTask(taskId: UUID())
        try transaction.apply(schedule: ScheduleMutation(), inserting: completion, deleting: nil)
        #expect(changes.revision == 1)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateCompletionHistory) {
            try transaction.apply(schedule: ScheduleMutation(), inserting: completion, deleting: nil)
        }
        #expect(changes.revision == 1)
    }

    @MainActor
    private final class ObservationFlag {
        var changed = false
    }

    private final class TestRouter: ScheduleRouter, HomeRouter {
        func showError(message: String) {}
        func dismissScreen() {}
        func presentDevSettings() {}
        func showRooms() {}
        func showSchedule() {}
        func presentScheduleTaskRescheduleSheet(task: ScheduleTaskRow, onReschedule: @escaping (Date) -> String?) {}
    }
}
