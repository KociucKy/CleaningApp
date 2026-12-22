import Foundation

// MARK: - SkipHistoryChange

@MainActor
enum SkipHistoryChange {
    case insert(SkippedTask)
    case delete(SkippedTask)

    var history: SkippedTask {
        switch self {
        case let .insert(item), let .delete(item): item
        }
    }

    var expectedStatus: ScheduledTaskStatus {
        switch self {
        case .insert: .planned
        case .delete: .skipped
        }
    }

    var resultingStatus: ScheduledTaskStatus {
        switch self {
        case .insert: .skipped
        case .delete: .planned
        }
    }
}
