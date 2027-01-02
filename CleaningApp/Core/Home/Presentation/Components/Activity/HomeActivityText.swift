import SwiftUI

// MARK: - HomeActivityText

@MainActor
enum HomeActivityText {
    // MARK: - Methods

    static func taskName(_ task: GamificationStats.RankedTask) -> Text {
        task.name.map { Text(verbatim: $0) } ?? Text("home.activity.unknown_task")
    }

    static func dateRange(_ range: ClosedRange<Date>) -> Text {
        if range.lowerBound == range.upperBound {
            Text(range.lowerBound, format: .dateTime.month(.abbreviated).day().year())
        } else {
            Text(
                range.lowerBound ..< range.upperBound,
                format: Date.IntervalFormatStyle(date: .abbreviated, time: .omitted)
            )
        }
    }
}
