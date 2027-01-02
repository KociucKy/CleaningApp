import SwiftUI

// MARK: - HomeNextTaskView

@MainActor
struct HomeNextTaskView: View {
    // MARK: - Properties

    let task: ScheduleTaskRow
    let onComplete: () -> Void
    let onMoveToTomorrow: () -> Void
    let onSkip: () -> Void

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(task.name)
                        .font(.headline)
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
                .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    Button("Move to tomorrow", systemImage: "calendar.badge.clock", action: onMoveToTomorrow)
                    Button("schedule.action.skip", systemImage: "arrowshape.turn.up.right", action: onSkip)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .accessibilityLabel("home.next_task.actions")
            }

            Button(action: onComplete) {
                Label("home.next_task.complete", systemImage: "checkmark")
                    .labelStyle(.titleAndIcon)
                    .font(.callout.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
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

#if DEBUG || DEV || MOCK
#Preview("Next task") {
    List {
        Section("home.next_task.title") {
            HomeNextTaskView(task: SchedulePreviewData.row(), onComplete: {}, onMoveToTomorrow: {}, onSkip: {})
        }
    }
}

#Preview("Large text") {
    List {
        Section("home.next_task.title") {
            HomeNextTaskView(
                task: SchedulePreviewData.row(name: "Clean the window frames and windowsill", room: "Upstairs living room"),
                onComplete: {}, onMoveToTomorrow: {}, onSkip: {}
            )
        }
    }
    .dynamicTypeSize(.accessibility1)
}
#endif
