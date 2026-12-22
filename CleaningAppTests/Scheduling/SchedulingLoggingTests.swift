import Foundation
import LogKit
import Testing
@testable import CleaningApp

// MARK: - SchedulingLoggingTests

@Suite(.tags(.home, .critical))
@MainActor
struct SchedulingLoggingTests {
    @Test func reportsScheduleIntegrityDiagnosticsThroughLogManager() {
        let sink = RecordingLogService()
        let scheduler = SchedulingService(logManager: LogManager(services: [sink]))
        let today = Date(timeIntervalSince1970: 1_792_411_200)
        let taskID = UUID()
        let firstID = UUID()
        let secondID = UUID()
        let first = ScheduledTask(id: firstID, taskId: taskID, scheduledDate: today,
                                  status: .postponed, sourceOccurrenceId: secondID)
        let second = ScheduledTask(id: secondID, taskId: taskID, scheduledDate: today,
                                   status: .postponed, sourceOccurrenceId: firstID)
        let skipped = ScheduledTask(taskId: UUID(), scheduledDate: today, status: .skipped)
        let missing = SkippedTask(taskId: UUID(), scheduledTaskId: UUID(), originalDate: today)
        let input = SchedulingInput(tasks: [], scheduledTasks: [first, second, skipped], completedTasks: [],
                                    skippedTasks: [missing], today: today, dailyLimit: 30, calendar: .current)

        _ = scheduler.makeMutation(input: input)

        let events = sink.events
        #expect(events.map(\.eventName) == [
            "Scheduling_InconsistentSkipHistory", "Scheduling_MissingSkipOccurrences",
            "Scheduling_InvalidOccurrenceChains"
        ])
        #expect(events.map(\.type) == [.warning, .info, .severe])
        #expect(events.compactMap { $0.parameters?["count"] as? Int } == [1, 1, 1])
    }

    @Test func doesNotReportDiagnosticsForCleanHistory() {
        let sink = RecordingLogService()
        let scheduler = SchedulingService(logManager: LogManager(services: [sink]))
        let input = SchedulingInput(tasks: [], scheduledTasks: [], completedTasks: [], skippedTasks: [],
                                    today: Date(), dailyLimit: 30, calendar: .current)

        _ = scheduler.makeMutation(input: input)

        #expect(sink.events.isEmpty)
    }

    private final class RecordingLogService: LogService, @unchecked Sendable {
        private let lock = NSLock()
        private var recordedEvents: [AnyLoggableEvent] = []

        var events: [AnyLoggableEvent] {
            lock.withLock { recordedEvents }
        }

        func trackEvent(event: any LoggableEvent) {
            lock.withLock { recordedEvents.append(AnyLoggableEvent(event)) }
        }

        func trackScreenEvent(event: any LoggableEvent) {}
        func identifyUser(userId: String, name: String?, email: String?) {}
        func addUserProperties(dict: [String: Any], isHighPriority: Bool) {}
        func deleteUserProfile() {}
    }
}
