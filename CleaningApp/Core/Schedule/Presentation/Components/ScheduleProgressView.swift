import SwiftUI

// MARK: - ScheduleProgressView

@MainActor
struct ScheduleProgressView: View {
    // MARK: - Properties

    let completedTaskCount: Int
    let total: Int
    var height: CGFloat = 6
    var fillColor: Color = .accentColor

    // MARK: - Body

    var body: some View {
        ProgressView(value: Double(completedTaskCount), total: Double(max(total, 1)))
            .progressViewStyle(BarStyle(height: height, fillColor: fillColor))
    }

    // MARK: - ProgressViewStyle

    @MainActor
    private struct BarStyle: ProgressViewStyle {
        let height: CGFloat
        let fillColor: Color
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            let progress = configuration.fractionCompleted ?? 0
            return GeometryReader { geometry in
                Capsule()
                    .fill(.secondary.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(fillColor)
                            .frame(width: geometry.size.width * progress)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: progress)
                    }
                }
            .frame(height: height)
            .accessibilityRepresentation {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
            }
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
