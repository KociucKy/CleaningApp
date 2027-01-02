import SwiftUI

// MARK: - HomeActivityMetric

@MainActor
enum HomeActivityMetric: CaseIterable {
    case currentStreak
    case longestStreak
    case week
    case month
    case year
    case mostCompleted

    // MARK: - Properties

    var appearance: HomeActivityMetricAppearance {
        switch self {
        case .currentStreak: .init(title: "home.activity.current_streak", icon: "flame.fill", color: .orange)
        case .longestStreak: .init(title: "home.activity.longest_streak", icon: "medal.fill", color: .teal)
        case .week: .init(title: "home.activity.this_week", icon: "calendar", color: .accentColor)
        case .month: .init(title: "home.activity.this_month", icon: "calendar", color: .blue)
        case .year: .init(title: "home.activity.this_year", icon: "chart.bar.xaxis", color: .indigo)
        case .mostCompleted: .init(title: "home.activity.most_completed", icon: "star.fill", color: .brown)
        }
    }

    var isFullWidth: Bool {
        self == .week || self == .mostCompleted
    }
}
