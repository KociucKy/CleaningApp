import Foundation
import Testing
@testable import CleaningApp

// MARK: - ScheduleFreshStartPresenterTests

@Suite(.tags(.home))
@MainActor
struct ScheduleFreshStartPresenterTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func keepScheduleResolvesTheOfferWithoutRebuildingThePlan() {
        let interactor = TestInteractor()
        let presenter = ScheduleFreshStartPresenter(interactor: interactor)
        let sheet = ScheduleFreshStartSheetPresenter(interactor: interactor, onFinish: presenter.finishFreshStart(at:))

        presenter.onAppBecameActive(at: today)
        presenter.onAppEnteredBackground(at: today)

        #expect(presenter.showsFreshStart)
        #expect(interactor.recordedDates.isEmpty)

        sheet.onKeepSchedulePressed(at: today)
        presenter.onAppEnteredBackground(at: today)

        #expect(!presenter.showsFreshStart)
        #expect(interactor.startDates.isEmpty)
        #expect(interactor.finishedDates == [today])
        #expect(interactor.recordedDates == [today])
    }

    @Test func failedRebuildLeavesThePromptOpenForRetry() {
        let interactor = TestInteractor()
        let presenter = ScheduleFreshStartPresenter(interactor: interactor)
        let sheet = ScheduleFreshStartSheetPresenter(interactor: interactor, onFinish: presenter.finishFreshStart(at:))
        presenter.onAppBecameActive(at: today)
        interactor.failsToStart = true

        sheet.onStartFreshPressed(at: today)

        #expect(sheet.showsError)
        #expect(presenter.showsFreshStart)
        #expect(interactor.finishedDates.isEmpty)

        interactor.failsToStart = false
        sheet.onStartFreshPressed(at: today)
        sheet.onStartFreshPressed(at: today)

        #expect(interactor.startDates == [today])
        #expect(interactor.finishedDates == [today])
        #expect(!sheet.showsError)
        #expect(!presenter.showsFreshStart)
    }

    private enum TestError: Error { case failed }

    private final class TestInteractor: ScheduleFreshStartInteractor, ScheduleFreshStartSheetInteractor {
        var failsToStart = false
        var startDates: [Date] = []
        var recordedDates: [Date] = []
        var finishedDates: [Date] = []
        #if DEV || MOCK
        var hasPendingScheduleSimulation: Bool { false }
        #endif

        func shouldOfferFreshStart(today: Date) throws -> Bool { true }

        func startFresh(today: Date) throws {
            if failsToStart { throw TestError.failed }
            startDates.append(today)
        }

        func recordScheduleActivity(at date: Date) {
            recordedDates.append(date)
        }

        func finishScheduleFreshStart(at date: Date) {
            finishedDates.append(date)
        }
    }
}
