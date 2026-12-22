import Foundation
import Testing
@testable import CleaningApp

// MARK: - RoomsDetailsTaskCompletionPresenterTests

@Suite(.tags(.rooms))
@MainActor
struct RoomsDetailsTaskCompletionPresenterTests {
    @Test func successfulCompletionClosesSheet() {
        let interactor = TestInteractor()
        let router = TestRouter()
        let presenter = RoomsDetailsTaskCompletionPresenter(interactor: interactor, router: router)

        presenter.onMarkAsCompletedButtonTapped(taskId: UUID(), roomId: nil, roomName: nil, taskName: "Task")

        #expect(interactor.saved != nil)
        #expect(router.dismissed)
        #expect(router.errors.isEmpty)
    }

    @Test func failedCompletionKeepsSheetOpenAndShowsError() {
        let interactor = TestInteractor()
        interactor.shouldFail = true
        let router = TestRouter()
        let presenter = RoomsDetailsTaskCompletionPresenter(interactor: interactor, router: router)

        presenter.onMarkAsCompletedButtonTapped(taskId: UUID(), roomId: nil, roomName: nil, taskName: "Task")

        #expect(!router.dismissed)
        #expect(router.errors.count == 1)
    }

    private enum TestError: Error { case failed }

    private final class TestInteractor: RoomsDetailsTaskCompletionInteractor {
        var saved: CompletedTask?
        var shouldFail = false

        func saveCompletedTask(_ item: CompletedTask) throws {
            if shouldFail { throw TestError.failed }
            saved = item
        }
    }

    private final class TestRouter: RoomsDetailsTaskCompletionRouter {
        var dismissed = false
        var errors: [String] = []

        func dismissScreen() { dismissed = true }
        func showError(message: String) { errors.append(message) }
    }
}
