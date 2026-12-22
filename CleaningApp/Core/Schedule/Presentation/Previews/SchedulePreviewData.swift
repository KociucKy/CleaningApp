#if DEBUG || DEV || MOCK
	import Foundation

	// MARK: - SchedulePreviewData

	@MainActor
	enum SchedulePreviewData {
		// MARK: - Tasks

		static func row(
			name: String = "Vacuum the floor",
			room: String = "Living Room",
			symbol: String = "sofa",
			duration: Int = 15,
			status: ScheduledTaskStatus = .planned,
			date: Date = .now,
			canUndoReschedule: Bool = false,
			isBacklog: Bool = false
		) -> ScheduleTaskRow {
			ScheduleTaskRow(
				id: UUID(), name: name, roomName: room, scheduledDate: date,
				duration: duration, symbolName: symbol, status: status,
				canUndoReschedule: canUndoReschedule, isBacklog: isBacklog
			)
		}

		static var statusRows: [ScheduleTaskRow] {
			[
				row(),
				row(name: "Wipe the counter", room: "Kitchen", symbol: "fork.knife", duration: 5, status: .completed),
				row(name: "Clean the mirror", room: "Bathroom", symbol: "shower", duration: 10, status: .skipped),
				row(name: "Change bed linen", room: "Bedroom", symbol: "bed.double", status: .postponed, canUndoReschedule: true),
				row(name: "Dust the shelves", room: "Living Room", status: .postponed, isBacklog: true),
				row(name: "Clean the oven", room: "Kitchen", symbol: "fork.knife", duration: 30, status: .cancelled)
			]
		}

		// MARK: - Days

		static func summary(
			day: ScheduleWeekday = .monday,
			tasks: [ScheduleTaskRow]
		) -> ScheduleDaySummary {
			let active = tasks.filter { $0.status == .planned || $0.status == .completed }
			let completed = active.filter { $0.status == .completed }.count
			let minutes = active.reduce(0) { $0 + $1.duration }
			let count = String.localizedStringWithFormat(
				String(localized: "schedule.summary.task_count"), Int64(active.count)
			)
			return ScheduleDaySummary(
				weekdayName: day.name,
				completionText: "\(completed)/\(active.count)",
				taskDescription: String(localized: .init(
					"schedule.summary.task_details", defaultValue: "\(count) • \(minutes) min planned"
				)),
				completedTaskCount: completed,
				progressTotal: active.count,
				showsEmptyState: tasks.isEmpty
			)
		}

	}
#endif
