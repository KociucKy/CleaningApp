import SwiftUI

// MARK: - HomeActivityView

@MainActor
struct HomeActivityView: View {
    // MARK: - Properties

    let stats: GamificationStats
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            streakSummary
            Divider()
            LabeledContent {
                if stats.totalTasksThisWeek > 0 {
                    Text("\(stats.tasksThisWeek) of \(stats.totalTasksThisWeek) completed")
                        .monospacedDigit()
                } else {
                    Text("home.activity.no_weekly_tasks")
                }
            } label: {
                Text("home.activity.this_week")
                    .fontWeight(.medium)
            }
            HomeActivityHeatmapView(activityData: stats.activityData)
        }
        .padding(.vertical, 6)
    }

    // MARK: - Views

    private var streakSummary: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text("home.activity.current_streak")
                } icon: {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(.orange)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)

                Text("\(stats.currentStreak) days")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 4) {
                Text("home.activity.longest_streak")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(stats.longestStreak) days")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Preview

#Preview("Activity") {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now)
    let remainingDaysThisWeek = (8 - calendar.component(.weekday, from: today)) % 7
    let activityData = Dictionary(uniqueKeysWithValues: (0 ..< (84 - remainingDaysThisWeek)).compactMap { offset in
        calendar.date(byAdding: .day, value: -offset, to: today).map { ($0, offset % 5) }
    })
    return List {
        Section("home.activity.title") {
            HomeActivityView(stats: GamificationStats(
                currentStreak: 5, longestStreak: 14, tasksThisWeek: 12, totalTasksThisWeek: 18,
                activityData: activityData
            ))
        }
    }
}
