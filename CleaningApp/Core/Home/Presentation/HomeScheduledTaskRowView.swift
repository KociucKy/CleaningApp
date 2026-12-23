import SwiftUI

// MARK: - HomeScheduledTaskRowView

@MainActor
struct HomeScheduledTaskRowView: View {
    // MARK: - Properties

    let row: HomeScheduledTaskRow
    let onCompletionTapped: () -> Void

    // MARK: - Body

    var body: some View {
        Button(action: onCompletionTapped) {
            HStack(spacing: 12) {
                Image(systemName: row.isCompleted ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundStyle(row.isCompleted ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name)
                    Text(row.roomName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(row.duration) min")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(row.isCompleted ? Text("schedule.status.completed") : Text("schedule.status.planned"))
        .accessibilityHint(row.isCompleted ? Text("Undo completion") : Text("Mark as completed"))
    }
}
