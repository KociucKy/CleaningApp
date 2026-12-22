import Foundation

// MARK: - ScheduleFreshStartSheetPresenter

@Observable
@MainActor
final class ScheduleFreshStartSheetPresenter {
    // MARK: - Properties

    private let interactor: any ScheduleFreshStartSheetInteractor
    private let onFinish: (Date) -> Void
    private var hasFinished = false
    private(set) var showsError = false

    // MARK: - Init

    init(interactor: any ScheduleFreshStartSheetInteractor, onFinish: @escaping (Date) -> Void) {
        self.interactor = interactor
        self.onFinish = onFinish
    }

    // MARK: - Actions

    func onStartFreshPressed(at date: Date = Date()) {
        guard !hasFinished else { return }
        do {
            try interactor.startFresh(today: date)
            finish(at: date)
        } catch {
            showsError = true
        }
    }

    func onKeepSchedulePressed(at date: Date = Date()) {
        guard !hasFinished else { return }
        finish(at: date)
    }

    private func finish(at date: Date) {
        hasFinished = true
        showsError = false
        onFinish(date)
    }
}
