import SwiftUI

// MARK: - HomeNextTaskView

@MainActor
struct HomeNextTaskView: View {
    // MARK: - Properties

    let task: ScheduleTaskRow
    let onComplete: () -> Void

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("home.next_task.title", systemImage: "arrow.right.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 8) {
                Text(task.name)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        roomLabel
                        durationLabel
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        roomLabel
                        durationLabel
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Button(action: onComplete) {
                Label("home.next_task.complete", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1)
                }
        }
    }

    // MARK: - Views

    private var roomLabel: some View {
        Label(task.roomName, systemImage: task.symbolName)
    }

    private var durationLabel: some View {
        Label("\(task.duration) minutes", systemImage: "clock")
    }
}

// MARK: - Preview

#Preview("Next task") {
    HomeNextTaskView(task: SchedulePreviewData.row(), onComplete: {})
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Large text") {
    HomeNextTaskView(
        task: SchedulePreviewData.row(name: "Clean the window frames and windowsill", room: "Upstairs living room"),
        onComplete: {}
    )
    .padding()
    .dynamicTypeSize(.accessibility1)
}
