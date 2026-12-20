import Foundation

// MARK: - ScheduleReadService

@MainActor
final class ScheduleReadService {
    // MARK: - Types

    @MainActor
    struct Input {
        let today: Date
        let calendar: Calendar
        let rooms: [Room]
        let tasks: [RoomTask]
        let occurrences: [ScheduledTask]
        let completions: [CompletedTask]
    }

    @MainActor
    private enum ReadError: Error {
        case invalidWeek
    }

    // MARK: - Properties

    private let rooms: RoomManager
    private let tasks: RoomTaskManager
    private let scheduled: ScheduledTaskManager
    private let completions: CompletedTaskManager

    // MARK: - Init

    init(rooms: RoomManager, tasks: RoomTaskManager, scheduled: ScheduledTaskManager,
         completions: CompletedTaskManager) {
        self.rooms = rooms
        self.tasks = tasks
        self.scheduled = scheduled
        self.completions = completions
    }

    // MARK: - Methods

    func fetch(today: Date, calendar: Calendar) throws -> ScheduleReadSnapshot {
        let allRooms = try rooms.fetchAll()
        let allTasks = try tasks.fetchAll()
        let week = try Self.week(containing: today, calendar: calendar)
        let weekOccurrences = try scheduled.fetchAll(from: week.start, through: week.end).filter {
            $0.scheduledDate < week.end
        }
        let completionIDs = weekOccurrences.filter {
            $0.status == .completed && $0.scheduledDate >= week.start && $0.scheduledDate < week.end
        }.map(\.id)
        let history = try completions.fetchForSchedule(from: week.start, until: week.end, occurrenceIDs: completionIDs)
        let occurrences: [ScheduledTask]
        if weekOccurrences.contains(where: { $0.status == .postponed }) {
            occurrences = try scheduled.fetchAll()
        } else {
            let linked = try scheduled.fetchAll(ids: history.compactMap(\.scheduledTaskId),
                                                outsideStart: week.start, until: week.end)
            occurrences = (weekOccurrences + linked).sorted { $0.scheduledDate < $1.scheduledDate }
        }
        let input = Input(today: today, calendar: calendar, rooms: allRooms, tasks: allTasks,
                          occurrences: occurrences, completions: history)
        return Self.makeSnapshot(input: input, week: week)
    }

    static func makeSnapshot(input: Input) throws -> ScheduleReadSnapshot {
        let week = try week(containing: input.today, calendar: input.calendar)
        return makeSnapshot(input: input, week: week)
    }

    // MARK: - Private

    private static func week(containing date: Date, calendar: Calendar) throws -> DateInterval {
        var mondayFirst = calendar
        mondayFirst.firstWeekday = 2
        guard let week = mondayFirst.dateInterval(of: .weekOfYear, for: calendar.startOfDay(for: date)) else {
            throw ReadError.invalidWeek
        }
        return week
    }

    private static func makeSnapshot(input: Input, week: DateInterval) -> ScheduleReadSnapshot {
        let rooms = input.rooms
        let tasks = input.tasks
        let occurrences = input.occurrences
        let completions = input.completions
        let calendar = input.calendar
        let roomsByID = Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, $0) })
        let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        let plannedSources = Set(occurrences.filter { $0.status == .planned }.compactMap(\.sourceOccurrenceId))
        let activeSources = Set(occurrences.filter { $0.status != .cancelled }.compactMap(\.sourceOccurrenceId))
        let backlogIDs = Set(SchedulingOccurrenceAnalyzer().backlogOccurrences(in: occurrences).map(\.id))
        let completionByOccurrence = Dictionary(completions.compactMap { completion in
            completion.scheduledTaskId.map { ($0, completion) }
        }, uniquingKeysWith: { $0.completedAt <= $1.completedAt ? $0 : $1 })

        var entries = occurrences.compactMap { occurrence -> ScheduleReadEntry? in
            let carriedMarker = occurrence.status == .postponed && occurrence.sourceOccurrenceId == nil
                && calendar.startOfDay(for: occurrence.originalScheduledDate)
                    < calendar.startOfDay(for: occurrence.scheduledDate)
                && activeSources.contains(occurrence.id)
            let completion = completionByOccurrence[occurrence.id]
            let date = occurrence.status == .completed && completion?.taskId == occurrence.taskId
                ? completion?.completedAt ?? occurrence.scheduledDate : occurrence.scheduledDate
            guard occurrence.status != .cancelled, !carriedMarker, date >= week.start, date < week.end,
                  let task = tasksByID[occurrence.taskId], let room = roomsByID[task.roomId] else { return nil }
            return ScheduleReadEntry(id: occurrence.id, task: task, room: room, date: date, status: occurrence.status,
                                     canUndoReschedule: occurrence.status == .postponed
                                         && plannedSources.contains(occurrence.id),
                                     isBacklog: backlogIDs.contains(occurrence.id), historyOnlyCompletionID: nil)
        }
        let occurrenceIDs = Set(occurrences.map(\.id))
        for completion in completions {
            guard completion.scheduledTaskId.map({ !occurrenceIDs.contains($0) }) ?? true,
                  completion.completedAt >= week.start, completion.completedAt < week.end,
                  let task = tasksByID[completion.taskId], let room = roomsByID[task.roomId] else { continue }
            entries.append(ScheduleReadEntry(id: completion.id, task: task, room: room, date: completion.completedAt,
                                             status: .completed, canUndoReschedule: false, isBacklog: false,
                                             historyOnlyCompletionID: completion.id))
        }
        let start = calendar.startOfDay(for: input.today)
        let hasUpcoming = occurrences.contains {
            $0.status == .planned && $0.scheduledDate >= start && $0.scheduledDate < week.end
        }
        return ScheduleReadSnapshot(entries: entries, hasUpcomingPlannedTasks: hasUpcoming)
    }
}
