import SwiftUI

// MARK: - HomeActivityStreakDetailsView

@MainActor
struct HomeActivityStreakDetailsView: View {
    // MARK: - Properties

    let streak: GamificationStats.Streak?
    let emptyMessage: LocalizedStringKey

    // MARK: - Body

    var body: some View {
        if let streak {
            HomeActivityText.dateRange(streak.dates)
                .fontWeight(.medium)
            LabeledContent("home.activity.completed_tasks", value: streak.completed.formatted())
        } else {
            Text(emptyMessage)
                .foregroundStyle(.secondary)
        }
    }
}
