import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - ScheduledTaskManagerTests

@Suite(.tags(.home))
@MainActor
struct ScheduledTaskManagerTests {
    // MARK: - Tests

    @Test(arguments: [false, true])
    func fetchPlannedBeforeBoundaryMatchesMappedStatuses(useSwiftData: Bool) throws {
        let repository: any ScheduledTaskRepository
        if useSwiftData {
            let container = try ModelContainer(for: ScheduledTaskEntity.self,
                                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            repository = SwiftDataScheduledTaskRepository(container: container)
        } else {
            repository = MockScheduledTaskRepository()
        }
        let manager = ScheduledTaskManager(repository: repository)
        let day = try makeDate()
        let end = try #require(Calendar.current.date(byAdding: .day, value: 1, to: day))
        let earlier = try #require(Calendar.current.date(byAdding: .day, value: -1, to: day))
        let overdue = ScheduledTask(taskId: UUID(), scheduledDate: earlier)
        let current = ScheduledTask(taskId: UUID(), scheduledDate: day)
        let next = ScheduledTask(taskId: UUID(), scheduledDate: end)
        for occurrence in [overdue, current, next] {
            try manager.save(occurrence)
        }
        for status in [ScheduledTaskStatus.completed, .skipped, .postponed, .cancelled] {
            try manager.save(ScheduledTask(taskId: UUID(), scheduledDate: day, status: status))
        }
        let unknown = ScheduledTaskEntity(taskId: UUID(), scheduledDate: day,
                                          originalScheduledDate: day, statusEncoded: "unknown")
        try repository.save(unknown)

        let planned = try manager.fetchPlanned(before: end)

        #expect(Set(planned.map(\.id)) == [overdue.id, current.id, unknown.id])
        #expect(planned.allSatisfy { $0.status == .planned })
    }

    @Test func fetchActiveOccurrences_excludesFinishedStates() throws {
        let taskID = UUID()
        let date = try makeDate()
        let planned = ScheduledTask(taskId: taskID, scheduledDate: date)
        let postponed = ScheduledTask(taskId: taskID, scheduledDate: date, status: .postponed)
        let completed = ScheduledTask(taskId: taskID, scheduledDate: date, status: .completed)
        let manager = ScheduledTaskManager(repository: MockScheduledTaskRepository())
        try manager.save(planned)
        try manager.save(postponed)
        try manager.save(completed)

        let activeOccurrences = try manager.fetchActiveOccurrences(for: taskID)

        #expect(Set(activeOccurrences.map(\.id)) == [planned.id, postponed.id])
    }

    @Test func fetchSuccessors_returnsOnlyLinkedOccurrences() throws {
        let date = try makeDate()
        let sourceID = UUID()
        let successor = ScheduledTask(
            taskId: UUID(),
            scheduledDate: date,
            sourceOccurrenceId: sourceID
        )
        let unrelated = ScheduledTask(taskId: UUID(), scheduledDate: date)
        let manager = ScheduledTaskManager(repository: MockScheduledTaskRepository())
        try manager.save(successor)
        try manager.save(unrelated)

        let successors = try manager.fetchSuccessors(for: sourceID)

        #expect(successors.map(\.id) == [successor.id])
    }

    // MARK: - Private

    private func makeDate() throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(
            calendar: calendar,
            timeZone: TimeZone(secondsFromGMT: 0),
            year: 2026,
            month: 10,
            day: 25
        )
        return try #require(calendar.date(from: components))
    }
}
