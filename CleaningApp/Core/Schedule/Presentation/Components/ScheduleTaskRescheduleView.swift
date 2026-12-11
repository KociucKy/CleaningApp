import SwiftUI

// MARK: - ScheduleTaskRescheduleView

@MainActor
struct ScheduleTaskRescheduleView: View {
    // MARK: - Properties

    let task: ScheduleTaskRow
    let onReschedule: (Date) -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var scheduledDate: Date
    @State private var errorMessage: String?

    // MARK: - Init

    init(
        task: ScheduleTaskRow,
        onReschedule: @escaping (Date) -> String?
    ) {
        self.task = task
        self.onReschedule = onReschedule
        let nextDay = Calendar.current.date(
            byAdding: .day,
            value: 1,
            to: task.scheduledDate
        ) ?? Date.now
        _scheduledDate = State(initialValue: max(nextDay, Calendar.current.startOfDay(for: .now)))
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(
                    String(localized: .init(
                        "schedule.reschedule.date",
                        defaultValue: "New date"
                    )),
                    selection: $scheduledDate,
                    in: Calendar.current.startOfDay(for: .now)...,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle(String(localized: .init(
                "schedule.reschedule.title",
                defaultValue: "Reschedule \(task.name)"
            )))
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
        }
        .presentationSizing(.fitted)
    }
}
