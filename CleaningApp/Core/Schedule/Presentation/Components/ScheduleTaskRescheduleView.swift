import SwiftUI
import FulhamKit

// MARK: - ScheduleTaskRescheduleView

@MainActor
struct ScheduleTaskRescheduleView: View {
	// MARK: - Properties
	
	@Environment(\.dismiss) private var dismiss
	@State private var scheduledDate: Date
	@State private var errorMessage: String?
	let task: ScheduleTaskRow
	let onReschedule: (Date) -> String?
	private let currentDate: () -> Date
	
	// MARK: - Init
	
	init(
		task: ScheduleTaskRow,
		currentDate: @escaping () -> Date = { .now },
		onReschedule: @escaping (Date) -> String?
	) {
		self.task = task
		self.onReschedule = onReschedule
		self.currentDate = currentDate
		let nextDay = Calendar.current.date(
			byAdding: .day,
			value: 1,
			to: task.scheduledDate
		) ?? currentDate()
		_scheduledDate = State(initialValue: max(nextDay, Calendar.current.startOfDay(for: currentDate())))
	}
	
	// MARK: - Body
	
	var body: some View {
		Form {
			DatePicker(
				String(localized: .init(
					"schedule.reschedule.date",
					defaultValue: "New date"
				)),
				selection: $scheduledDate,
				in: Calendar.current.startOfDay(for: currentDate())...,
				displayedComponents: .date
			)
			.datePickerStyle(.graphical)
			if let errorMessage {
				Text(errorMessage)
					.foregroundStyle(FKColor.Status.error)
			}
		}
		.navigationTitle(
			String(localized: .init(
				"schedule.reschedule.title",
				defaultValue: "Reschedule \(task.name)"
			))
		)
		.toolbarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .cancellationAction) {
				Button("common.action.cancel", action: dismiss.callAsFunction)
			}
			ToolbarItem(placement: .confirmationAction) {
				Button("common.action.save") {
					if let message = onReschedule(scheduledDate) {
						errorMessage = message
					} else {
						dismiss()
					}
				}
				.disabled(Calendar.current.isDate(
					scheduledDate,
					inSameDayAs: task.scheduledDate
				))
			}
		}
		.onChange(of: scheduledDate) { _, _ in errorMessage = nil }
		.presentationSizing(.fitted)
	}
}

// MARK: - Preview

#if DEBUG || DEV || MOCK
	extension ScheduleTaskRescheduleView {
		init(previewTask: ScheduleTaskRow, errorMessage: String) {
			self.init(task: previewTask, onReschedule: { _ in errorMessage })
			_errorMessage = State(initialValue: errorMessage)
		}
	}
#endif


#Preview("Choose a date") {
	RouterView { _ in
		ScheduleTaskRescheduleView(task: SchedulePreviewData.row(), onReschedule: { _ in nil })
	}
}

#Preview("Validation error") {
	RouterView { _ in
		ScheduleTaskRescheduleView(
			previewTask: SchedulePreviewData.row(),
			errorMessage: String(localized: "schedule.error.reschedule_capacity")
		)
	}
}

#Preview("Long task name") {
	RouterView { _ in
		ScheduleTaskRescheduleView(
			task: SchedulePreviewData.row(name: "Clean the window frames and the windowsill"),
			onReschedule: { _ in nil }
		)
	}
	.dynamicTypeSize(.accessibility1)
}
