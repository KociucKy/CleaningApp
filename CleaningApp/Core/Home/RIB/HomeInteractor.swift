import Foundation
import NavigationKit

// MARK: - HomeInteractor

@MainActor
protocol HomeInteractor {
	var onboardingCompletionToken: Int { get }
	var scheduleRevision: Int { get }
	func ensureScheduleCurrent(today: Date) throws
	func fetchAllRooms() throws -> [Room]
	func fetchAllRoomTasks() throws -> [RoomTask]
	func fetchAllScheduledTasks() throws -> [ScheduledTask]
	func activeBacklogOccurrences(in scheduledTasks: [ScheduledTask], asOf date: Date) -> [ScheduledTask]
}

extension CoreInteractor: HomeInteractor {}
