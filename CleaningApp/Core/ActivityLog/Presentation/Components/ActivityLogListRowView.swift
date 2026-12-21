import FulhamKit
import SwiftUI

struct ActivityLogListRowView: View {
	@Environment(\.locale) private var locale
	let completedTask: CompletedTask

	var body: some View {
		VStack(alignment: .leading) {
			Text(taskName)
				.font(FKTypography.bodyBold)
			if completedTask.roomId == nil, completedTask.scheduledTaskId != nil {
				Text(String(localized: .init(
					"activity_log.inferred_room",
					defaultValue: "Room based on the task’s current room"
				)))
				.font(FKTypography.footnoteEmphasis)
				.foregroundStyle(.secondary)
			}
			Text(completedTask.completedAt.formatted())
				.font(FKTypography.footnoteEmphasis)
				.foregroundStyle(.secondary)
		}
	}

	private var taskName: String {
		if let taskName = completedTask.taskName {
			return taskName
		}
		if let currentTaskName = completedTask.currentTaskName {
			return String(localized: .init("activity_log.current_task_name", defaultValue: "Current task: \(currentTaskName)"))
		}
		return String(localized: "activity_log.no_task_name", locale: locale)
	}
}

#Preview {
	ActivityLogListRowView(
		completedTask: CompletedTask(
			taskId: UUID(),
			taskName: "Sweep the floor",
			completedAt: Date()
		)
	)
}
