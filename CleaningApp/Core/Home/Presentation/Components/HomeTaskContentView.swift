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

// MARK: - Previews

#if DEBUG || DEV || MOCK
    #Preview("Next task") {
        homeTaskContentPreview(task: SchedulePreviewData.row(), hasTasks: true)
    }

    #Preview("More tasks") {
        homeTaskContentPreview(task: SchedulePreviewData.row(), hasTasks: true, otherTasks: 3)
    }

    #Preview("Actions disabled") {
        homeTaskContentPreview(task: SchedulePreviewData.row(), hasTasks: true, actionsEnabled: false)
    }

    #Preview("Setup needed") {
        homeTaskContentPreview(emptyState: .needsSetup)
    }

    #Preview("Rest day") {
        homeTaskContentPreview(emptyState: .restDay)
    }

    #Preview("All completed") {
        homeTaskContentPreview(hasTasks: true)
    }

    #Preview("No content") {
        homeTaskContentPreview()
    }

    @MainActor
    private func homeTaskContentPreview(
        task: ScheduleTaskRow? = nil,
        emptyState: HomeEmptyState? = nil,
        hasTasks: Bool = false,
        actionsEnabled: Bool = true,
        otherTasks: Int = 0
    ) -> some View {
        List {
            Section {
                HomeTaskContentView(
                    task: task,
                    emptyState: emptyState,
                    todayScheduledTaskRowsAreNotEmpty: hasTasks,
                    firstSectionEntranceIndex: 0,
                    nextTasksEntranceIndex: 1,
                    entranceStartedAt: nil,
                    areTaskActionsEnabled: actionsEnabled,
                    otherRemainingTaskCount: otherTasks,
                    onOpenRoomsTapped: {},
                    onViewScheduleTapped: {},
                    onCompletionToggled: { _ in },
                    onMoveToTomorrowTapped: { _ in },
                    onSkipTaskTapped: { _ in }
                )
            } header: {
                if task != nil {
                    Text("home.next_task.title")
                }
            }
        }
    }
#endif
