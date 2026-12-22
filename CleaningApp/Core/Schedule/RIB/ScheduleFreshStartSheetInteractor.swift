import Foundation

// MARK: - ScheduleFreshStartSheetInteractor

@MainActor
protocol ScheduleFreshStartSheetInteractor {
    func startFresh(today: Date) throws
}

extension CoreInteractor: ScheduleFreshStartSheetInteractor {}
