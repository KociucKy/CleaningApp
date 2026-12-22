import SwiftUI
import FulhamKit

// MARK: - ScheduleDaySummaryView

@MainActor
struct ScheduleDaySummaryView: View {
	// MARK: - Properties
	
	let summary: ScheduleDaySummary
	
	// MARK: - Body
	
	var body: some View {
		if summary.showsEmptyState {
			ScheduleEmptyDayView(weekdayName: summary.weekdayName)
		} else {
			VStack(alignment: .leading, spacing: FKSpacing.default) {
				HStack(alignment: .firstTextBaseline) {
					Text(summary.weekdayName)
						.font(FKTypography.statValue)
					
					Spacer()
					
					Text(summary.completionText)
						.font(FKTypography.secondaryLabel)
						.fontWeight(.semibold)
						.foregroundStyle(.accent)
						.contentTransition(.numericText(value: Double(summary.completedTaskCount)))
						.animation(.smooth(duration: 0.35), value: summary.completionText)
				}
				
				Text(summary.taskDescription)
					.font(FKTypography.secondaryLabel)
					.foregroundStyle(.secondary)
				
					ScheduleProgressView(
						completedTaskCount: summary.completedTaskCount,
						total: summary.progressTotal
					)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(FKSpacing.large)
			.background(FKColor.Background.canvas)
			.accessibilityElement(children: .combine)
		}
	}
}

// MARK: - Preview

#Preview("Not started") {
	ScheduleDaySummaryView(summary: SchedulePreviewData.summary(tasks: [SchedulePreviewData.row()]))
}

#Preview("In progress") {
	ScheduleDaySummaryView(summary: SchedulePreviewData.summary(tasks: SchedulePreviewData.statusRows))
}

#Preview("Completed") {
	ScheduleDaySummaryView(summary: SchedulePreviewData.summary(
		tasks: [
			SchedulePreviewData.row(status: .completed),
			SchedulePreviewData.row(name: "Wipe the counter", status: .completed)
		]
	))
}

#Preview("Empty") {
	ScheduleDaySummaryView(summary: SchedulePreviewData.summary(day: .friday, tasks: []))
}
