import Charts
import SwiftUI

// MARK: - HomeActivityPeriodDetailsView

@MainActor
struct HomeActivityPeriodDetailsView: View {
    // MARK: - Properties

    let period: GamificationStats.Period
    let unit: Calendar.Component
    let colors: HomeActivityCardColors
    @ScaledMetric(relativeTo: .body) private var chartHeight = 120.0

    // MARK: - Body

    var body: some View {
        if period.completed > 0 {
            LabeledContent("home.activity.active_days", value: period.activeDays.formatted())
            Chart(period.buckets, id: \.date) { bucket in
                BarMark(
                    x: .value(String(localized: "home.activity.date_axis"), bucket.date, unit: unit),
                    y: .value(String(localized: "home.activity.completed_tasks"), bucket.completed)
                )
                .foregroundStyle(colors.accentInk(unit == .month ? .indigo : .blue))
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) {
                    AxisValueLabel(format: unit == .month ? .dateTime.month(.abbreviated) : .dateTime.day())
                }
            }
            .frame(height: chartHeight)
        } else {
            Text("home.activity.no_period_completions")
                .foregroundStyle(.secondary)
        }
    }
}
