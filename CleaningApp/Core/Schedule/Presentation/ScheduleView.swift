import SwiftUI
import FulhamKit

// MARK: - ScheduleView

@MainActor
struct ScheduleView: View {
	// MARK: - Properties
	
	@State private var presenter: SchedulePresenter
	@State private var selectedDay: ScheduleWeekday?
	@State private var displayedDate: Date?
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.tabBarSelection) private var selectedTab
	
	// MARK: - Init
	
	init(presenter: SchedulePresenter) {
		_presenter = State(initialValue: presenter)
		_selectedDay = State(initialValue: .monday)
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
		.scrollPosition(id: $selectedDay, anchor: .center)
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
					Button("schedule.action.try_again", systemImage: "arrow.clockwise") { refreshSchedule() }
						.buttonStyle(.borderedProminent)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.background(FKColor.Background.primary)
			}
		}
		.onAppear {
			refreshSchedule(resetSelection: true)
		}
		.onChange(of: scenePhase) { _, phase in
			if phase == .active, isSelectedTab { refreshSchedule() }
		}
		.onChange(of: presenter.scheduleRevision) { _, _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshIfChanged(today: Date()) }
		}
		.onChange(of: selectedTab) { _, _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshIfChanged(today: Date()) }
		}
		.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
			if scenePhase == .active, isSelectedTab { refreshSchedule() }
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
								selectedDay = weekday
							}
						} label: {
							let isSelected = selectedDay == weekday
							
							HStack {
								Image(systemName: isSelected ? "checkmark" : "")
								Text(weekday.name)
							}
						}
					}
				} label: {
					Text(selectedDay?.name ?? "")
				}
				.disabled(presenter.scheduleLoadError != nil)
			}
		}
	}

	private func refreshSchedule(resetSelection: Bool = false) {
		let today = Date()
		let dayChanged = displayedDate.map { !Calendar.current.isDate($0, inSameDayAs: today) } ?? true
		presenter.ensureSchedule(today: today)
		if presenter.scheduleLoadError == nil {
			if resetSelection || dayChanged { selectedDay = presenter.currentWeekday }
			displayedDate = today
		}
	}

	private var isSelectedTab: Bool {
		selectedTab.map { $0 == String(localized: "tab.schedule") } ?? true
	}
}

// MARK: - Preview

#Preview {
	let container = DevPreview.shared.container
	let interactor = CoreInteractor(container: container)
	let builder = CoreBuilder(interactor: interactor)
	
	return RouterView { router in
		ScheduleView(
			presenter: SchedulePresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: builder)
			)
		)
	}
}
