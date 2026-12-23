import SwiftUI

// MARK: - ScheduleProgressView

@MainActor
struct ScheduleProgressView: View {
    // MARK: - Properties

    let completedTaskCount: Int
    let total: Int
    var height: CGFloat = 6
    var fillColor: Color = .accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: CGFloat {
        guard total > 0 else {
            return 0
        }

        return CGFloat(completedTaskCount) / CGFloat(total)
    }

    // MARK: - Body

    var body: some View {
        Capsule()
            .fill(.secondary.opacity(0.2))
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(fillColor)
                    .scaleEffect(x: progress, anchor: .leading)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: progress)
            }
            .frame(height: height)
            .accessibilityRepresentation {
                ProgressView(value: Double(completedTaskCount), total: Double(total))
            }
    }
}

// MARK: - Preview

#Preview("Progress states") {
	VStack(alignment: .leading, spacing: 20) {
		Text("Not started")
		ScheduleProgressView(completedTaskCount: 0, total: 4)
		Text("In progress")
		ScheduleProgressView(completedTaskCount: 2, total: 4)
		Text("Completed")
		ScheduleProgressView(completedTaskCount: 4, total: 4)
		Text("No tasks")
		ScheduleProgressView(completedTaskCount: 0, total: 0)
	}
	.padding()
}
