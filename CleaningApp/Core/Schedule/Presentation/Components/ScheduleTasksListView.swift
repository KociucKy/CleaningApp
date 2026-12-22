import SwiftUI

// MARK: - ScheduleTasksListView

@MainActor
struct ScheduleTasksListView: View {
	// MARK: - Properties
	
	@State private var taskToReschedule: ScheduleTaskRow?
	let summary: ScheduleDaySummary
	let tasks: [ScheduleTaskRow]
	let isReadOnly: Bool
	let onComplete: (ScheduleTaskRow) -> Void
	let onSkip: (ScheduleTaskRow) -> Void
	let onReschedule: (ScheduleTaskRow, Date) -> String?
	let onUndoReschedule: (ScheduleTaskRow) -> Void
	let onRetry: (ScheduleTaskRow) -> Void
	let onUncomplete: (ScheduleTaskRow) -> Void
	var currentDate: () -> Date = { .now }
	
	// MARK: - Body
	
	var body: some View {
		List {
			Section {
				ScheduleDaySummaryView(summary: summary)
					.removeListRowFormatting()
			}

			Section {
				ForEach(tasks) { task in
					taskCard(task)
				}
			}
		}
		.containerRelativeFrame(.horizontal)
		.animation(.snappy, value: tasks)
		.sheet(item: $taskToReschedule) { task in
			ScheduleTaskRescheduleView(task: task, currentDate: currentDate) { scheduledDate in
				withAnimation(.snappy) {
					onReschedule(task, scheduledDate)
				}
			}
		}
	}

	// MARK: - Views
	
	@ViewBuilder
	private func taskCard(_ task: ScheduleTaskRow) -> some View {
		taskCardContent(task)
			.accessibilityHidden(!isReadOnly && (task.status == .planned || task.status == .completed))
			.contentShape(.rect)
			.overlay {
				if !isReadOnly, task.status == .planned || task.status == .completed {
					taskInteractionButton(task)
				}
			}
			.contextMenu {
				if !isReadOnly {
					taskContextMenu(task)
				}
			}
	}

	@ViewBuilder
	private func taskInteractionButton(_ task: ScheduleTaskRow) -> some View {
		if task.status == .planned {
			completionButton(task)
				.accessibilityAction(named: Text("schedule.action.reschedule")) {
					taskToReschedule = task
				}
				.accessibilityAction(named: Text("schedule.action.skip")) {
					withAnimation(.snappy) { onSkip(task) }
				}
		} else {
			completionButton(task)
		}
	}

	private func completionButton(_ task: ScheduleTaskRow) -> some View {
		Button {
			withAnimation(.snappy) {
				if task.status == .planned {
					onComplete(task)
				} else {
					onUncomplete(task)
				}
			}
		} label: {
			Rectangle()
				.fill(.clear)
				.contentShape(.rect)
		}
		.buttonStyle(.fkFade)
		.accessibilityLabel(task.status == .planned
			? String(localized: .init(
				"schedule.accessibility.complete_label",
				defaultValue: "\(task.name), \(task.roomName), \(task.duration) min, mark complete"
			))
			: String(localized: .init(
				"schedule.accessibility.uncomplete_label",
				defaultValue: "\(task.name), \(task.roomName), \(task.duration) min, undo completion"
			)))
		.accessibilityValue(task.statusDescription)
	}

	@ViewBuilder
	private func taskContextMenu(_ task: ScheduleTaskRow) -> some View {
		switch task.status {
		case .planned:
			Button(
				String(localized: .init(
					"schedule.action.reschedule",
					defaultValue: "Reschedule task"
				)),
				systemImage: "calendar.badge.clock"
			) {
				taskToReschedule = task
			}

			Button(
				String(localized: .init(
					"schedule.action.skip",
					defaultValue: "Skip task"
				)),
				systemImage: "arrowshape.turn.up.right"
			) {
				withAnimation(.snappy) {
					onSkip(task)
				}
			}

		case .skipped:
			Button(
				String(localized: .init(
					"schedule.action.retry",
					defaultValue: "Retry"
				)),
				systemImage: "arrow.uturn.backward"
			) {
				withAnimation(.snappy) {
					onRetry(task)
				}
			}

		case .postponed:
			if task.canUndoReschedule {
				Button(
					String(localized: .init(
						"schedule.action.undo_reschedule",
						defaultValue: "Undo reschedule"
					)),
					systemImage: "arrow.uturn.backward"
				) {
					withAnimation(.snappy) {
						onUndoReschedule(task)
					}
				}
			}

		case .completed, .cancelled:
			EmptyView()
		}
	}
	
	private func taskCardContent(_ task: ScheduleTaskRow) -> some View {
		ScheduleTaskCardView(
			task: task,
			isReadOnly: isReadOnly,
			onRetryButtonTapped: onRetry,
			onUndoRescheduleButtonTapped: onUndoReschedule
		)
	}
}

// MARK: - Preview

#Preview("Mixed task statuses") {
	let tasks = SchedulePreviewData.statusRows
	ScheduleTasksListView(
		summary: SchedulePreviewData.summary(tasks: tasks), tasks: tasks, isReadOnly: false,
		onComplete: { _ in }, onSkip: { _ in }, onReschedule: { _, _ in nil },
		onUndoReschedule: { _ in }, onRetry: { _ in }, onUncomplete: { _ in }
	)
}

#Preview("Read-only day") {
	let tasks = SchedulePreviewData.statusRows
	ScheduleTasksListView(
		summary: SchedulePreviewData.summary(day: .tuesday, tasks: tasks), tasks: tasks, isReadOnly: true,
		onComplete: { _ in }, onSkip: { _ in }, onReschedule: { _, _ in nil },
		onUndoReschedule: { _ in }, onRetry: { _ in }, onUncomplete: { _ in }
	)
}

#Preview("Empty day") {
	ScheduleTasksListView(
		summary: SchedulePreviewData.summary(day: .friday, tasks: []), tasks: [], isReadOnly: false,
		onComplete: { _ in }, onSkip: { _ in }, onReschedule: { _, _ in nil },
		onUndoReschedule: { _ in }, onRetry: { _ in }, onUncomplete: { _ in }
	)
}

#Preview("Completed day") {
	let tasks = [
		SchedulePreviewData.row(status: .completed),
		SchedulePreviewData.row(name: "Wipe the counter", status: .completed)
	]
	ScheduleTasksListView(
		summary: SchedulePreviewData.summary(day: .wednesday, tasks: tasks), tasks: tasks, isReadOnly: false,
		onComplete: { _ in }, onSkip: { _ in }, onReschedule: { _, _ in nil },
		onUndoReschedule: { _ in }, onRetry: { _ in }, onUncomplete: { _ in }
	)
}
