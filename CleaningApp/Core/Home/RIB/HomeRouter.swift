// MARK: - HomeRouter

@MainActor
protocol HomeRouter {
    func dismissScreen()
    func presentDevSettings()
    func showRooms()
    func showSchedule()
    func showError(message: String)
}

extension CoreRouter: HomeRouter {}
