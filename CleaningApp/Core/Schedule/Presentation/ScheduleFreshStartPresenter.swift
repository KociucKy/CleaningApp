import Foundation

// MARK: - ScheduleFreshStartPresenter

@Observable
@MainActor
final class ScheduleFreshStartPresenter {
    // MARK: - Properties

    private let interactor: any ScheduleFreshStartInteractor
    private var recordsActivity = false
    var showsFreshStart = false

    // MARK: - Init

    init(interactor: any ScheduleFreshStartInteractor) {
        self.interactor = interactor
    }

    // MARK: - Actions

    func onAppBecameActive(at date: Date = Date()) {
        guard !showsFreshStart else { return }
        recordsActivity = false
        do {
            if try interactor.shouldOfferFreshStart(today: date) {
                showsFreshStart = true
            } else {
                finishFreshStart(at: date)
            }
        } catch {
            // Keep the previous activity date for the next foreground check.
        }
    }

    func onAppEnteredBackground(at date: Date = Date()) {
        if recordsActivity {
            interactor.recordScheduleActivity(at: date)
        }
    }

    func onOnboardingCompleted(at date: Date = Date()) {
        interactor.recordScheduleActivity(at: date)
        recordsActivity = true
    }

    #if DEV || MOCK
    func onDevSettingsDismissed() {
        if interactor.hasPendingScheduleSimulation {
            onAppBecameActive()
        }
    }
    #endif

    func finishFreshStart(at date: Date) {
        interactor.finishScheduleFreshStart(at: date)
        recordsActivity = true
        showsFreshStart = false
    }
}
