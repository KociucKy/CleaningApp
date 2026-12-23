import Foundation

// MARK: - HomeScheduledTaskRow

@MainActor
struct HomeScheduledTaskRow: Identifiable, Equatable {
    // MARK: - Properties

    let id: UUID
    let name: String
    let roomName: String?
    let scheduledDate: Date
    let duration: Int
    let status: ScheduledTaskStatus
}
