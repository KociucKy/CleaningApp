import FulhamKit
import SwiftUI

struct ActivityLogListRowView: View {
	let completedTask: CompletedTask

	var body: some View {
		VStack(alignment: .leading) {
			if let taskName = completedTask.taskName {
				Text(taskName)
					.font(FKTypography.bodyBold)
			} else if let currentTaskName = completedTask.currentTaskName {
				Text(String(localized: .init("activity_log.current_task_name", defaultValue: "Current task: \(currentTaskName)")))
					.font(FKTypography.bodyBold)
			} else {
				Text("activity_log.no_task_name")
					.font(FKTypography.bodyBold)
			}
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
