import SwiftUI
import FulhamKit

struct HomeSummaryView: View {
	// MARK: - Constants

	private enum Constants {
		static let progressBarHeight: CGFloat = 12
	}

	// MARK: - Properties

	var entranceIndex: Int
	var entranceStartedAt: Date?
	var completedTaskCount: Int
	var todayScheduledTaskRowsCount: Int
	var remainingMinutes: Int

	// MARK: - Body

	var body: some View {
		VStack(alignment: .leading, spacing: FKSpacing.medium) {
			progressSummary(total: todayScheduledTaskRowsCount)
			if remainingMinutes > 0 {
				Text(String(localized: .init(
					"home.progress.remaining_time",
					defaultValue: "Time left: ~\(remainingMinutes) min"
				)))
				.font(FKTypography.secondaryLabel)
				.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, FKSpacing.extraSmall)
		.modifier(HomeListEntranceModifier(
			index: entranceIndex,
			startedAt: entranceStartedAt
		))

	}

	// MARK: - Views

	private func progressSummary(total: Int) -> some View {
		return VStack(alignment: .leading, spacing: FKSpacing.default) {
			ScheduleProgressView(
				completedTaskCount: completedTaskCount,
				total: total,
				height: Constants.progressBarHeight,
				fillColor: completedTaskCount == total ? .green : .accentColor
			)
			HStack(alignment: .firstTextBaseline) {
				Text("\(completedTaskCount) of \(total) completed")
				Spacer(minLength: FKSpacing.default)
				Text(Double(completedTaskCount) / Double(total), format: .percent.precision(.fractionLength(0)))
					.monospacedDigit()
					.accessibilityHidden(true)
			}
			.font(FKTypography.secondaryLabel)
			.fontWeight(.medium)
		}
	}
}

// MARK: - Previews

#Preview("No tasks done") {
	List {
		HomeSummaryView(
			entranceIndex: 0,
			entranceStartedAt: .now,
			completedTaskCount: 0,
			todayScheduledTaskRowsCount: 4,
			remainingMinutes: 20
		)
	}
}

#Preview("Half done") {
	List {
		HomeSummaryView(
			entranceIndex: 0,
			entranceStartedAt: .now,
			completedTaskCount: 1,
			todayScheduledTaskRowsCount: 2,
			remainingMinutes: 10
		)
	}
}

#Preview("All tasks done") {
	List {
		HomeSummaryView(
			entranceIndex: 0,
			entranceStartedAt: .now,
			completedTaskCount: 6,
			todayScheduledTaskRowsCount: 6,
			remainingMinutes: 41
		)
	}
}
