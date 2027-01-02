// swiftformat:disable sortImports
import SwiftUI
import FulhamKit
import NavigationKit

// swiftformat:enable sortImports

// MARK: - HomeView

@MainActor
struct HomeView: View {
	// MARK: - Properties
	
	@Environment(\.homeCompletionConfettiTrigger) private var homeCompletionConfettiTrigger
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.tabBarSelection) private var selectedTab
	@State private var presenter: HomeViewPresenter
	@State private var scrollViewport: CGRect = .zero
	@State private var entranceStartedAt: Date?
	@State private var isEntranceActive = false
	
	// MARK: - Init
	
	init(presenter: HomeViewPresenter) {
		_presenter = State(initialValue: presenter)
	}
	
	// MARK: - Body
	
	var body: some View {
		// A custom FulhamKit list is planned for the entrance animation.
		List {
			if presenter.scheduleLoadError == nil, presenter.todayScheduledTaskRows.isNotEmpty {
				progressSummarySection
			}
			nextTaskSection

			if presenter.scheduleLoadError == nil {
				activitySection

				if let stats = presenter.gamificationStats {
					gamificationStatsSection(stats: stats)
					HomeActivityChartsView(
						thisWeek: stats.thisWeekCompletions,
						lastWeek: stats.lastWeekCompletions,
						entranceIndex: EntranceIndex.activityCharts.rawValue,
						entranceStartedAt: entranceStartedAt,
						scrollViewport: scrollViewport
					)
				}
			}
		}
		.sensoryFeedback(.success, trigger: presenter.completionCelebrationTrigger)
		.onChange(of: presenter.completionCelebrationTrigger) {
			homeCompletionConfettiTrigger?.wrappedValue += 1
		}
		.onGeometryChange(for: CGRect.self) { geometry in
			geometry.frame(in: .global)
		} action: { viewport in
			scrollViewport = viewport
		}
		.navigationTitle(Text(presenter.today, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()))
		.toolbarTitleDisplayMode(.inlineLarge)
		.scrollEdgeEffectStyle(.soft, for: .top)
		.onAppear {
			if isSelectedTab {
				startEntrance()
			}
			presenter.refreshToday()
		}
		.onDisappear {
			isEntranceActive = false
		}
		.onChange(of: scenePhase) { _, phase in
			if phase == .active, isSelectedTab {
				presenter.refreshToday()
			}
		}
		.onChange(of: presenter.scheduleRevision) { _, _ in
			if scenePhase == .active, isSelectedTab {
				presenter.refreshIfScheduleChanged()
			}
		}
		.onChange(of: selectedTab) { _, _ in
			if isSelectedTab {
				startEntrance()
				if scenePhase == .active {
					presenter.refreshIfScheduleChanged()
				}
			} else {
				isEntranceActive = false
			}
		}
		.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
			if scenePhase == .active, isSelectedTab {
				presenter.refreshToday()
			}
		}
		.onChange(of: presenter.onboardingCompletionToken) { _, _ in
			presenter.refreshToday()
		}
		.toolbar {
#if DEV || MOCK
			ToolbarItem(placement: .topBarTrailing) {
				Button {
					presenter.showDevSettings()
				} label: {
					Image(systemName: "hammer.fill")
				}
			}
#endif
		}
	}
	
	// MARK: - Views

	private var progressSummarySection: some View {
		Section("home.progress.title") {
			HomeSummaryView(
				entranceIndex: EntranceIndex.firstSection.rawValue,
				entranceStartedAt: entranceStartedAt,
				completedTaskCount: presenter.completedTaskCount,
				todayScheduledTaskRowsCount: presenter.todayScheduledTaskRows.count,
				remainingMinutes: presenter.remainingMinutes
			)
		}
	}

	private var nextTaskSection: some View {
		Section {
			if let message = presenter.scheduleLoadError {
				scheduleErrorView(message: message)
			} else {
				HomeTaskContentView(
					task: presenter.nextTask,
					emptyState: presenter.emptyState,
					todayScheduledTaskRowsAreNotEmpty: presenter.todayScheduledTaskRows.isNotEmpty,
					firstSectionEntranceIndex: EntranceIndex.firstSection.rawValue,
					nextTasksEntranceIndex: EntranceIndex.nextTask.rawValue,
					entranceStartedAt: entranceStartedAt,
					areTaskActionsEnabled: presenter.areTaskActionsEnabled,
					otherRemainingTaskCount: presenter.otherRemainingTaskCount,
					onOpenRoomsTapped: presenter.onOpenRoomsTapped,
					onViewScheduleTapped: presenter.onViewScheduleTapped,
					onCompletionToggled: { task in
						presenter.onCompletionToggled(task)
					},
					onMoveToTomorrowTapped: { task in
						presenter.onMoveToTomorrowTapped(task)
					},
					onSkipTaskTapped: { task in
						presenter.onSkipTaskTapped(task)
					}
				)
			}
		} header: {
			if presenter.scheduleLoadError == nil, presenter.nextTask != nil {
				Text("home.next_task.title")
			}
		}
	}

	private var activitySection: some View {
		Section("home.activity.title") {
			if let stats = presenter.gamificationStats {
				HomeActivityHeatmapView(activityData: stats.activityData)
					.padding(.vertical, FKSpacing.small)
					.modifier(HomeListEntranceModifier(
						index: EntranceIndex.activity.rawValue,
						startedAt: entranceStartedAt,
						scrollViewport: scrollViewport
					))
			} else if presenter.isActivityUnavailable {
				Text("home.activity.unavailable")
					.foregroundStyle(.secondary)
				Button("schedule.action.try_again", systemImage: "arrow.clockwise") {
					presenter.refreshToday()
				}
			} else {
				ProgressView()
			}
		}
	}

	private func gamificationStatsSection(stats: GamificationStats) -> some View {
		Section("home.activity.summary_title") {
			HomeActivityView(stats: stats)
				.modifier(HomeListEntranceModifier(
					index: EntranceIndex.activitySummary.rawValue,
					startedAt: entranceStartedAt,
					scrollViewport: scrollViewport
				))
				.padding(Layout.activitySummaryInset)
				.removeListRowFormatting()
		}
	}

	@ViewBuilder
	private func scheduleErrorView(message: String) -> some View {
		ContentUnavailableView {
			Label("schedule.error.load_title", systemImage: "exclamationmark.triangle")
		} description: {
			Text(message)
		} actions: {
			Button("schedule.action.try_again", systemImage: "arrow.clockwise") {
				presenter.refreshToday()
			}
			.buttonStyle(.borderedProminent)
		}

	}
}

// MARK: - Actions

private extension HomeView {
	var isSelectedTab: Bool {
		selectedTab.map { $0 == String(localized: "tab.home") } ?? true
	}
	
	func startEntrance() {
		guard !isEntranceActive else { return }
		isEntranceActive = true
		entranceStartedAt = .now
	}
}

// MARK: - Constants

private extension HomeView {
	enum Layout {
		static let activitySummaryInset: CGFloat = 2
	}
	
	enum EntranceIndex: Int {
		case firstSection
		case nextTask
		case activity
		case activitySummary
		case activityCharts
	}
}

// MARK: - Preview

#Preview {
	let container = DevPreview.shared.container
	let builder = CoreBuilder(interactor: CoreInteractor(container: container))
	
	return RouterView { router in
		builder.homeView(router: router)
	}
	.modifier(HomeCompletionCelebrationModifier())
}

#Preview("Setup needed") {
	let preview = DevPreview(
		roomRepository: MockRoomRepository(items: []),
		taskRepository: MockRoomTaskRepository(items: [])
	)
	let builder = CoreBuilder(interactor: CoreInteractor(container: preview.container))
	return builder.tabBarView()
}

#Preview("In progress") {
	homeDashboardPreview(completedCount: 1)
}

#Preview("All completed") {
	homeDashboardPreview()
}

@MainActor
private func homeDashboardPreview(completedCount: Int? = nil) -> some View {
	let room = RoomEntity(name: "Kitchen", icon: "Kitchen", isCustom: false)
	let estimatedDuration = 10
	let tasks = ["Wipe the counters", "Clean the sink", "Sweep the floor"].map { name in
		RoomTaskEntity(
			name: name,
			room: room,
			frequencyEncoded: FrequencyEncoder().encode(.daily),
			estimatedDuration: estimatedDuration
		)
	}
	let preview = DevPreview(
		roomRepository: MockRoomRepository(items: [room]),
		taskRepository: MockRoomTaskRepository(items: tasks)
	)
	let today = Calendar.current.startOfDay(for: .now)
	let completedTaskCount = completedCount ?? tasks.count
	for (index, task) in tasks.enumerated() {
		let occurrence = ScheduledTask(
			taskId: task.id, scheduledDate: today, status: index < completedTaskCount ? .completed : .planned
		)
		try? preview.scheduledTaskManager.save(occurrence)
		if index < completedTaskCount {
			try? preview.completedTaskManager.save(CompletedTask(
				taskId: task.id, roomId: room.id, roomName: room.name, taskName: task.name,
				scheduledTaskId: occurrence.id, completedAt: today
			))
		}
	}
	let builder = CoreBuilder(interactor: CoreInteractor(container: preview.container))
	return RouterView { router in
		builder.homeView(router: router)
	}
	.modifier(HomeCompletionCelebrationModifier())
}
