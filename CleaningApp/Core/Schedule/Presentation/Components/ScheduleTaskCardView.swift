import SwiftUI
import FulhamKit

// MARK: - ScheduleTaskCardView

@MainActor
struct ScheduleTaskCardView: View {
	// MARK: - Properties
	
	let task: ScheduleTaskRow
	var onRetryButtonTapped: ((ScheduleTaskRow) -> Void)?
	var onUndoRescheduleButtonTapped: ((ScheduleTaskRow) -> Void)?
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	
	// MARK: - Body
	
	var body: some View {
		let isCompleted = task.status == .completed
		let isSkipped = task.status == .skipped
		let isMuted = isSkipped || task.status == .postponed
		let isInactive = isCompleted || isMuted
		HStack(spacing: FKSpacing.large) {
			Image(systemName: task.symbolName)
				.font(FKTypography.sectionHeader)
				.foregroundStyle(isMuted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.accent.gradient))
				.padding(FKSpacing.default)
				.background((isMuted ? Color.secondary : Color.accentColor).opacity(0.2), in: .circle)
				.frame(width: 28)
				.scaleEffect(isInactive ? 0.9 : 1)
				.symbolEffect(.bounce, value: task.status)
				.accessibilityHidden(true)
			
			VStack(alignment: .leading, spacing: FKSpacing.extraSmall) {
				Text(task.name)
					.font(FKTypography.ctaLabel)
					.strikethrough(isInactive, color: .secondary)
					.foregroundStyle(isInactive ? .secondary : .primary)
				
				Text(String(localized: .init(
					"schedule.task.detail",
					defaultValue: "\(task.roomName) • \(task.duration) min"
				)))
				.font(FKTypography.secondaryLabel)
				.foregroundStyle(.secondary)
			}
			.accessibilityElement(children: .ignore)
			.accessibilityLabel(task.accessibilityLabel)
			.accessibilityValue(task.statusDescription)
			
			Spacer()
			if task.status != .planned {
				Text(task.statusDescription)
					.font(FKTypography.secondaryLabel)
					.foregroundStyle(.secondary)
					.transition(reduceMotion ? .identity : .opacity)
					.accessibilityHidden(true)
			}
			trailingAction
		}
		.frame(maxWidth: .infinity)
		.animation(reduceMotion ? nil : .snappy, value: task.status)
		.keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? nil : task.status) { content, scale in
			content.scaleEffect(reduceMotion ? 1 : scale)
		} keyframes: { _ in
			CubicKeyframe(0.96, duration: 0.08)
			SpringKeyframe(1.0, duration: 0.32, spring: .bouncy)
		}
		.symbolEffectsRemoved(reduceMotion)
		.transaction { transaction in
			if reduceMotion {
				transaction.animation = nil
				transaction.disablesAnimations = true
			}
		}
	}
	
	// MARK: - Views
	
	@ViewBuilder
	private var trailingAction: some View {
		ZStack {
			if task.status == .skipped {
				if let onRetryButtonTapped {
					Button {
						onRetryButtonTapped(task)
					} label: {
						Image(systemName: "arrow.clockwise")
					}
					.buttonStyle(.borderless)
					.accessibilityLabel(String(localized: .init(
						"schedule.accessibility.retry_task",
						defaultValue: "Retry \(task.name)"
					)))
					.transition(reduceMotion ? .identity : .scale.combined(with: .opacity))
				}
			} else if task.canUndoReschedule, let onUndoRescheduleButtonTapped {
				Button {
					onUndoRescheduleButtonTapped(task)
				} label: {
					Image(systemName: "arrow.uturn.backward")
				}
				.buttonStyle(.borderless)
				.accessibilityLabel(String(localized: .init(
					"schedule.accessibility.undo_reschedule_task",
					defaultValue: "Undo reschedule for \(task.name)"
				)))
				.transition(reduceMotion ? .identity : .scale.combined(with: .opacity))
			} else {
				Image(systemName: task.status == .completed ? "checkmark" : "circle")
					.font(FKTypography.sectionHeader)
					.foregroundStyle(task.status == .completed ? AnyShapeStyle(.accent.gradient) : AnyShapeStyle(.tertiary))
					.contentTransition(reduceMotion ? .identity : .symbolEffect(.replace, options: .speed(2)))
					.symbolEffect(.bounce, options: .speed(2), value: task.status)
					.transition(reduceMotion ? .identity : .scale.combined(with: .opacity))
					.accessibilityHidden(true)
			}
		}
	}
}

// MARK: - Preview

#Preview("Planned") {
	ScheduleTaskCardView(task: SchedulePreviewData.row())
		.padding()
}

#Preview("Toggle completion") {
	@Previewable @State var isCompleted = false
	VStack(spacing: 20) {
		ScheduleTaskCardView(task: SchedulePreviewData.row(status: isCompleted ? .completed : .planned))
		Button("Toggle completion") {
			withAnimation(.snappy) { isCompleted.toggle() }
		}
	}
	.padding()
}

#Preview("Task statuses and actions") {
	List(SchedulePreviewData.statusRows) { task in
		ScheduleTaskCardView(
			task: task,
			onRetryButtonTapped: { _ in }, onUndoRescheduleButtonTapped: { _ in }
		)
	}
}

#Preview("Read-only task statuses") {
	List(SchedulePreviewData.statusRows) { task in
		ScheduleTaskCardView(task: task)
	}
}

#Preview("Long task name") {
	ScheduleTaskCardView(
		task: SchedulePreviewData.row(
			name: "Clean the window frames and the windowsill",
			room: "Upstairs living room", duration: 45
		)
	)
	.padding()
	.dynamicTypeSize(.accessibility1)
}
