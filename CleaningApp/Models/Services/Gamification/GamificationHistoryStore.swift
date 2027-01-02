import Foundation

// MARK: - GamificationHistoryStore

@MainActor
final class GamificationHistoryStore {
    // MARK: - Properties

    private var index: GamificationHistoryIndex?

    // MARK: - Methods

    func makeStats(
        schedule: ScheduleReadSnapshot, now: Date, calendar: Calendar, load: () throws -> [CompletedTask]
    ) throws -> GamificationStats {
        if let index { return index.makeStats(schedule: schedule, now: now, calendar: calendar) }
        let loaded = GamificationHistoryIndex(completions: try load(), now: now, calendar: calendar)
        index = loaded
        return loaded.makeStats(schedule: schedule, now: now, calendar: calendar)
    }

    func apply(inserting: CompletedTask?, deleting: CompletedTask?, updating: CompletedTask?) {
        index?.apply(inserting: inserting, deleting: deleting, updating: updating)
    }

    func invalidate() {
        index = nil
    }
}
