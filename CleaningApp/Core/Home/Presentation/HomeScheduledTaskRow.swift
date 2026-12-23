import Foundation

// MARK: - HomeScheduledTaskRow

@MainActor
struct HomeScheduledTaskRow: Identifiable, Equatable {
    // MARK: - Properties

    let id: UUID
    let name: String
    let roomName: String
    let duration: Int
    let isCompleted: Bool
    let historyOnlyCompletionID: UUID?
}
