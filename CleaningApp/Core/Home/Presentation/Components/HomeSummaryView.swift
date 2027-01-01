import SwiftUI
import FulhamKit

struct HomeSummaryView: View {
	var body: some View {
		VStack(alignment: .leading, spacing: FKSpacing.medium) {
			progressSummary(total: presenter.todayScheduledTaskRows.count)
			if presenter.remainingMinutes > 0 {
				Text(String(localized: .init(
					"home.progress.remaining_time",
					defaultValue: "Time left: ~\(presenter.remainingMinutes) min"
				)))
				.font(.subheadline)
				.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, FKSpacing.extraSmall)
		.modifier(HomeListEntranceModifier(
			index: EntranceIndex.firstSection.rawValue,
			startedAt: entranceStartedAt
		))

	}

	private func progressSummary(total: Int) -> some View {
		let completed = presenter.completedTaskCount
		return VStack(alignment: .leading, spacing: FKSpacing.default) {
			ScheduleProgressView(
				completedTaskCount: completed,
				total: total,
				height: Layout.progressBarHeight,
				fillColor: completed == total ? .green : .accentColor
			)
			HStack(alignment: .firstTextBaseline) {
				Text("\(completed) of \(total) completed")
				Spacer(minLength: FKSpacing.default)
				Text(Double(completed) / Double(total), format: .percent.precision(.fractionLength(0)))
					.monospacedDigit()
					.accessibilityHidden(true)
			}
			.font(.subheadline.weight(.medium))
		}
	}
}


