import SwiftUI
import FulhamKit

struct HomeTaskContentView: View {
	var task: ScheduleTaskRow?
	var emptyState: HomeEmptyState?
	var todayScheduledTaskRowsAreNotEmpty: Bool
	var firstSectionEntranceIndex: Int
	var nextTasksEntranceIndex: Int
	var entranceStartedAt: Date?
	var areTaskActionsEnabled: Bool
	var otherRemainingTaskCount: Int
	var onOpenRoomsTapped: () -> Void
	var onViewScheduleTapped: () -> Void
	var onCompletionToggled: (ScheduleTaskRow) -> Void
	var onMoveToTomorrowTapped: (ScheduleTaskRow) -> Void
	var onSkipTaskTapped: (ScheduleTaskRow) -> Void
	
	var body: some View {
		if let task {
			HomeNextTaskView(
				task: task,
				onComplete: { onCompletionToggled(task) },
				onMoveToTomorrow: { onMoveToTomorrowTapped(task) },
				onSkip: { onSkipTaskTapped(task) }
			)
			.disabled(!areTaskActionsEnabled)
			.modifier(
				HomeListEntranceModifier(
					index: nextTasksEntranceIndex,
					startedAt: entranceStartedAt
				)
			)
		} else if let emptyState {
			HomeEmptyStateView(state: emptyState, onOpenRoomsTapped: onOpenRoomsTapped)
				.modifier(
					HomeListEntranceModifier(
						index: firstSectionEntranceIndex,
						startedAt: entranceStartedAt
					)
				)
		} else if todayScheduledTaskRowsAreNotEmpty {
			VStack(alignment: .leading, spacing: FKSpacing.default) {
				Label("home.completed.title", systemImage: "checkmark.seal.fill")
					.font(.title2.weight(.semibold))
					.foregroundStyle(.green)
				Text("home.completed.subtitle")
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
			.padding(.vertical, FKSpacing.default)
			.accessibilityElement(children: .combine)
			.modifier(
				HomeListEntranceModifier(
					index: nextTasksEntranceIndex,
					startedAt: entranceStartedAt
				)
			)
		}
		if todayScheduledTaskRowsAreNotEmpty{
			Button {
				onViewScheduleTapped()
			} label: {
				HStack {
					Label("home.next_task.view_schedule", systemImage: "calendar")
					Spacer()
					if otherRemainingTaskCount > 0 {
						Text(String.localizedStringWithFormat(
							String(localized: "home.next_task.more_count"),
							Int64(otherRemainingTaskCount)
						))
						.font(.subheadline)
						.foregroundStyle(.secondary)
					}
				}
			}
			.modifier(
				HomeListEntranceModifier(
					index: nextTasksEntranceIndex,
					startedAt: entranceStartedAt
				)
			)
		}
	}
}
