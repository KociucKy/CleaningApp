import Foundation
import Testing
@testable import CleaningApp

// MARK: - ScheduleEditPresenterTests

@Suite(.tags(.home))
@MainActor
struct ScheduleEditPresenterTests {
    @Test func settingsFailureShowsErrorAndKeepsPreviousLimit() {
        let interactor = TestSettingsInteractor()
        let router = TestSettingsRouter()
        let presenter = SettingsPresenter(interactor: interactor, router: router)
        presenter.fetchSettings()
        interactor.shouldFail = true

        presenter.updateDailyScheduleLimit(20)

        #expect(presenter.dailyScheduleLimit == 30)
        #expect(router.messages.count == 1)
    }

    @Test func settingsReadFailureCanBeRetried() {
        let interactor = TestSettingsInteractor()
        let presenter = SettingsPresenter(interactor: interactor, router: TestSettingsRouter())
        interactor.shouldFailRead = true

        presenter.fetchSettings()
        #expect(presenter.scheduleLimitLoadFailed)
        #expect(!presenter.hasLoadedScheduleLimit)
        presenter.updateDailyScheduleLimit(20)
        #expect(interactor.limit == 30)
        interactor.shouldFailRead = false
        interactor.limit = 45
        presenter.fetchSettings()
        #expect(!presenter.scheduleLimitLoadFailed)
        #expect(presenter.hasLoadedScheduleLimit)
        #expect(presenter.dailyScheduleLimit == 45)
    }

    @Test func successfulUpdateUsesTheCommittedValueWithoutASecondRead() {
        let interactor = TestSettingsInteractor()
        let router = TestSettingsRouter()
        let presenter = SettingsPresenter(interactor: interactor, router: router)
        presenter.fetchSettings()
        interactor.shouldFailRead = true

        presenter.updateDailyScheduleLimit(20)

        #expect(presenter.dailyScheduleLimit == 20)
        #expect(router.messages.isEmpty)
    }

    @Test func taskEditPreservesLearnedDuration() {
        let interactor = TestTaskInteractor()
        let router = TestTaskRouter()
        let original = RoomTask(name: "Task", roomId: UUID(), frequency: .daily,
                                estimatedDuration: .fifteenMinutes, learnedDuration: 17)
        var saved: RoomTask?
        let presenter = AddCustomTaskSheetPresenter(interactor: interactor, router: router,
                                                    roomId: original.roomId, task: original) { saved = $0 }
        presenter.taskName = "Renamed"

        presenter.onSaveButtonPressed()

        #expect(interactor.updated?.learnedDuration == 17)
        #expect(saved?.learnedDuration == 17)
        #expect(router.dismissed)
    }

    @Test func taskEditFailureShowsErrorWithoutDismissing() {
        let interactor = TestTaskInteractor()
        interactor.shouldFail = true
        let router = TestTaskRouter()
        let original = RoomTask(name: "Task", roomId: UUID(), frequency: .daily,
                                estimatedDuration: .fifteenMinutes)
        var saved = false
        let presenter = AddCustomTaskSheetPresenter(interactor: interactor, router: router,
                                                    roomId: original.roomId, task: original) { _ in saved = true }

        presenter.onSaveButtonPressed()

        #expect(!saved)
        #expect(!router.dismissed)
        #expect(router.messages.count == 1)
    }

    private enum TestError: Error { case failed }

    private final class TestSettingsInteractor: SettingsInteractor {
        var limit = 30
        var shouldFail = false
        var shouldFailRead = false
        func dailyScheduleLimit() throws -> Int {
            if shouldFailRead { throw TestError.failed }
            return limit
        }
        func updateDailyScheduleLimit(_ dailyLimit: Int) throws -> Int {
            if shouldFail { throw TestError.failed }
            limit = dailyLimit
            return limit
        }
    }

    private final class TestSettingsRouter: SettingsRouter {
        var messages: [String] = []
        func dismissScreen() {}
        func showError(message: String) { messages.append(message) }
    }

    private final class TestTaskInteractor: AddCustomTaskSheetInteractor {
        var updated: RoomTask?
        var shouldFail = false
        func saveRoomTask(_ task: RoomTask) throws { try updateRoomTask(task) }
        func updateRoomTask(_ task: RoomTask) throws {
            if shouldFail { throw TestError.failed }
            updated = task
        }
    }

    private final class TestTaskRouter: AddCustomTaskSheetRouter {
        var dismissed = false
        var messages: [String] = []
        func dismissScreen() { dismissed = true }
        func showError(message: String) { messages.append(message) }
    }
}
