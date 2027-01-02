import SwiftUI

// MARK: - HomeActivityRankedTasksView

@MainActor
struct HomeActivityRankedTasksView: View {
    // MARK: - Properties

    let tasks: [GamificationStats.RankedTask]

    // MARK: - Body

    var body: some View {
        if let leader = tasks.first {
            Text("home.activity.all_time")
                .fontWeight(.medium)
            ForEach(tasks, id: \.id) { task in
                LabeledContent {
                    Text(task.completed, format: .number)
                        .monospacedDigit()
                } label: {
                    HomeActivityText.taskName(task)
                }
            }
            LabeledContent {
                Text(leader.lastCompletedAt, format: .dateTime.month(.abbreviated).day().year())
            } label: {
                Text("home.activity.last_completed")
            }
        } else {
            Text("home.activity.no_period_completions")
                .foregroundStyle(.secondary)
        }
    }
}
