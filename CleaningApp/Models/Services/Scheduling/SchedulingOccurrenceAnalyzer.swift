import Foundation

// MARK: - SchedulingOccurrenceAnalyzer

@MainActor
final class SchedulingOccurrenceAnalyzer {
    // MARK: - Methods

    func analyze(
        scheduledTasks: [ScheduledTask],
        horizon: SchedulingHorizon,
        calendar: Calendar
    ) -> SchedulingOccurrenceAnalysis {
        let invalidTaskIDs = invalidChainTaskIDs(in: scheduledTasks)
        return SchedulingOccurrenceAnalysis(
            preservedOccurrences: sorted(
                scheduledTasks.filter {
                    let day = calendar.startOfDay(for: $0.scheduledDate)
                    return $0.status == .planned && day >= horizon.startDate && day <= horizon.endDate
                }
            ),
            overdueOccurrences: sorted(
                scheduledTasks.filter {
                    $0.status == .planned && calendar.startOfDay(for: $0.scheduledDate) < horizon.startDate
                }
            ),
            backlogOccurrences: backlogOccurrences(in: scheduledTasks, excluding: invalidTaskIDs),
            invalidTaskIDs: invalidTaskIDs
        )
    }

    func backlogOccurrences(in scheduledTasks: [ScheduledTask]) -> [ScheduledTask] {
        backlogOccurrences(in: scheduledTasks, excluding: invalidChainTaskIDs(in: scheduledTasks))
    }

    func hasValidChain(for taskID: UUID, in scheduledTasks: [ScheduledTask]) -> Bool {
        !invalidChainTaskIDs(in: scheduledTasks).contains(taskID)
    }

    // MARK: - Private

    private func backlogOccurrences(
        in scheduledTasks: [ScheduledTask],
        excluding invalidTaskIDs: Set<UUID>
    ) -> [ScheduledTask] {
        let sourceIDs = Set(scheduledTasks.compactMap { occurrence in
            occurrence.status == .cancelled ? nil : occurrence.sourceOccurrenceId
        })
        return sorted(scheduledTasks.filter {
            $0.status == .postponed && !sourceIDs.contains($0.id) && !invalidTaskIDs.contains($0.taskId)
        })
    }

    private func invalidChainTaskIDs(in scheduledTasks: [ScheduledTask]) -> Set<UUID> {
        let occurrencesByID = Dictionary(grouping: scheduledTasks, by: \.id)
        let activeOccurrences = scheduledTasks.filter { $0.status != .cancelled }
        let childrenBySource = Dictionary(grouping: activeOccurrences.compactMap { occurrence in
            occurrence.sourceOccurrenceId.map { ($0, occurrence) }
        }, by: { $0.0 })
        var invalidTaskIDs = Set<UUID>()

        markDuplicateOccurrences(in: occurrencesByID, invalidTaskIDs: &invalidTaskIDs)
        markBranchedChains(in: childrenBySource, occurrencesByID: occurrencesByID, invalidTaskIDs: &invalidTaskIDs)
        markInvalidLinks(in: activeOccurrences, occurrencesByID: occurrencesByID, invalidTaskIDs: &invalidTaskIDs)
        return invalidTaskIDs
    }

    private func markDuplicateOccurrences(
        in occurrencesByID: [UUID: [ScheduledTask]], invalidTaskIDs: inout Set<UUID>
    ) {
        for occurrences in occurrencesByID.values where occurrences.count > 1 {
            invalidTaskIDs.formUnion(occurrences.map(\.taskId))
        }
    }

    private func markBranchedChains(
        in childrenBySource: [UUID: [(UUID, ScheduledTask)]], occurrencesByID: [UUID: [ScheduledTask]],
        invalidTaskIDs: inout Set<UUID>
    ) {
        for children in childrenBySource.values where children.count > 1 {
            invalidTaskIDs.formUnion(children.map { $0.1.taskId })
            if let sourceID = children.first?.0, let sources = occurrencesByID[sourceID] {
                invalidTaskIDs.formUnion(sources.map(\.taskId))
            }
        }
    }

    private func markInvalidLinks(
        in activeOccurrences: [ScheduledTask], occurrencesByID: [UUID: [ScheduledTask]],
        invalidTaskIDs: inout Set<UUID>
    ) {
        var inspectedIDs = Set<UUID>()
        for occurrence in activeOccurrences {
            var current = occurrence
            var visited = Set<UUID>()
            while let sourceID = current.sourceOccurrenceId {
                if inspectedIDs.contains(current.id) {
                    break
                }
                guard visited.insert(current.id).inserted,
                      let sources = occurrencesByID[sourceID], sources.count == 1,
                      let source = sources.first else {
                    invalidTaskIDs.insert(occurrence.taskId)
                    break
                }
                guard source.taskId == occurrence.taskId,
                      source.status == .postponed || source.status == .skipped else {
                    invalidTaskIDs.formUnion([occurrence.taskId, source.taskId])
                    break
                }
                current = source
            }
            inspectedIDs.formUnion(visited)
        }
    }

    private func sorted(_ occurrences: [ScheduledTask]) -> [ScheduledTask] {
        occurrences.sorted {
            if $0.scheduledDate != $1.scheduledDate {
                return $0.scheduledDate < $1.scheduledDate
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}
