import NavigationKit
import SwiftUI
import FulhamKit

// MARK: - ScheduleView

@MainActor
struct ScheduleView: View {
	// MARK: - Properties
	
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.tabBarSelection) private var selectedTab
	@State private var presenter: SchedulePresenter
	
	// MARK: - Init
	
	init(presenter: SchedulePresenter) {
		_presenter = State(initialValue: presenter)
	}
	
	// MARK: - Body
	
	var body: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 0) {
				ForEach(ScheduleWeekday.allCases) { day in
					ScheduleTasksListView(
						summary: presenter.summary(for: day),
						tasks: presenter.tasks(for: day),
							isReadOnly: presenter.isReadOnly(day),
						onComplete: { task in
							presenter.complete(task)
						},
						onSkip: { task in
							presenter.skip(task)
						},
						onReschedule: { task, scheduledDate in
							presenter.reschedule(task, for: scheduledDate)
						},
						onUndoReschedule: { task in
							presenter.undoReschedule(task)
						},
						onRetry: { task in
							presenter.undoSkip(task)
						},
						onUncomplete: { task in
							presenter.uncomplete(task)
						}
					)
				}
			}
			.scrollTargetLayout()
		}
		.scrollTargetBehavior(.paging)
		.scrollPosition(id: $presenter.selectedDay, anchor: .center)
		.scrollEdgeEffectStyle(.soft, for: .top)
		.background(FKColor.Background.primary)
		.allowsHitTesting(presenter.scheduleLoadError == nil)
		.accessibilityHidden(presenter.scheduleLoadError != nil)
		.overlay {
			if let message = presenter.scheduleLoadError {
				ContentUnavailableView {
					Label("schedule.error.load_title", systemImage: "exclamationmark.triangle")
				} description: {
					Text(message)
				} actions: {
					Button("schedule.action.try_again", systemImage: "arrow.clockwise") { presenter.refreshSchedule() }
						.buttonStyle(.borderedProminent)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.background(FKColor.Background.primary)
			}
		}
		.onAppear {
			presenter.refreshSchedule(resetSelection: true)
		}
		.onChange(of: scenePhase) { _, phase in
			if phase == .active, isSelectedTab { presenter.refreshSchedule() }
		}
		.onChange(of: presenter.scheduleRevision) { _, _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshIfChanged(today: Date()) }
		}
		.onChange(of: selectedTab) { _, _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshIfChanged(today: Date()) }
		}
		.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshSchedule() }
		}
		.navigationTitle("schedule.nav_title")
		.navigationSubtitle("schedule.nav_subtitle")
		.toolbarTitleDisplayMode(.inlineLarge)
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					ForEach(ScheduleWeekday.allCases) { weekday in
						Button {
							withAnimation(.smooth) {
								presenter.selectedDay = weekday
							}
						} label: {
							let isSelected = presenter.selectedDay == weekday
							
							HStack {
								Image(systemName: isSelected ? "checkmark" : "")
								Text(weekday.name)
							}
						}
					}
				} label: {
					Text(presenter.selectedDay?.name ?? "")
				}
				.disabled(presenter.scheduleLoadError != nil)
			}
		}
	}

	private var isSelectedTab: Bool {
		selectedTab.map { $0 == String(localized: "tab.schedule") } ?? true
	}
}

// MARK: - Preview

#Preview("Normal state") {
	let container = DevPreview().container
	let builder = CoreBuilder(interactor: CoreInteractor(container: container))

	return RouterView { router in
		builder.scheduleView(router: router)
	}
}

#Preview("Many tasks") {
	let rooms = RoomEntity.mocks
	let names = [
		"Vacuum the floor", "Dust the shelves", "Wipe the table", "Clean the windows",
		"Fluff the cushions", "Wipe the lamps", "Clean the TV screen", "Sweep the floor",
		"Wipe the counter", "Clean the sink", "Empty the bin", "Wipe the appliances",
		"Clean the hob", "Wipe the cupboard doors", "Clean the tap", "Sweep the kitchen",
		"Make the bed", "Change the sheets", "Dust the bedside tables", "Tidy the wardrobe",
		"Vacuum under the bed", "Wipe the mirror", "Clean the windowsill", "Empty the laundry basket"
	]
	let tasks = names.enumerated().map { index, name in
		RoomTaskEntity(
			name: name,
			room: rooms[index % rooms.count],
			frequencyEncoded: FrequencyEncoder().encode(.daily),
			estimatedDuration: 5
		)
	}
	let preview = DevPreview(
		roomRepository: MockRoomRepository(items: rooms),
		taskRepository: MockRoomTaskRepository(items: tasks)
	)
	let today = Calendar.current.startOfDay(for: .now)
	for task in tasks {
		try? preview.scheduledTaskManager.save(ScheduledTask(taskId: task.id, scheduledDate: today))
	}
	let builder = CoreBuilder(interactor: CoreInteractor(container: preview.container))

	return RouterView { router in
		builder.scheduleView(router: router)
	}
}

#Preview("Empty state") {
	let container = DevPreview(taskRepository: MockRoomTaskRepository(items: [])).container
	let builder = CoreBuilder(interactor: CoreInteractor(container: container))

	return RouterView { router in
		builder.scheduleView(router: router)
	}
}

#Preview("Error state") {
	let container = DevPreview(
		roomRepository: MockRoomRepository(error: NSError(domain: "SchedulePreview", code: 404)),
		taskRepository: MockRoomTaskRepository(items: [])
	).container
	let builder = CoreBuilder(interactor: CoreInteractor(container: container))

	return RouterView { router in
		builder.scheduleView(router: router)
	}
}
