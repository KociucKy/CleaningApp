import Foundation

// MARK: - SkipHistoryIntegrityAnalyzer

@MainActor
final class SkipHistoryIntegrityAnalyzer {
    func inconsistentOccurrenceIDs(
        occurrences: [ScheduledTask],
        history: [SkippedTask]
    ) -> Set<UUID> {
        let historyByOccurrence = Dictionary(grouping: history.compactMap { item in
            item.scheduledTaskId.map { ($0, item) }
        }, by: { $0.0 })

        return Set(occurrences.compactMap { occurrence in
            let entries = historyByOccurrence[occurrence.id] ?? []
            if occurrence.status == .skipped {
                guard entries.count == 1,
                      entries.first?.1.taskId == occurrence.taskId,
                      entries.first?.1.originalDate == occurrence.originalScheduledDate else {
                    return occurrence.id
                }
            } else if !entries.isEmpty {
                return occurrence.id
            }
            return nil
        })
    }

    func historyIDsWithMissingOccurrences(
        occurrences: [ScheduledTask],
        history: [SkippedTask]
    ) -> Set<UUID> {
        let occurrenceIDs = Set(occurrences.map(\.id))
        return Set(history.compactMap { item in
            guard let occurrenceID = item.scheduledTaskId, !occurrenceIDs.contains(occurrenceID) else {
                return nil
            }
            return item.id
        })
    }
}
