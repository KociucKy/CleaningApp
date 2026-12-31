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

			Section {
				if let message = presenter.scheduleLoadError {
					scheduleErrorView(message: message)
				} else {
					taskContent
					if presenter.todayScheduledTaskRows.isNotEmpty {
						Button {
							presenter.onViewScheduleTapped()
						} label: {
							HStack {
								Label("home.next_task.view_schedule", systemImage: "calendar")
								Spacer()
								if presenter.otherRemainingTaskCount > 0 {
									Text(String.localizedStringWithFormat(
										String(localized: "home.next_task.more_count"),
										Int64(presenter.otherRemainingTaskCount)
									))
									.font(.subheadline)
									.foregroundStyle(.secondary)
								}
							}
						}
					}
				}
			} header: {
				if presenter.scheduleLoadError == nil, presenter.nextTask != nil {
					Text("home.next_task.title")
				}
			}
			
			if presenter.scheduleLoadError == nil {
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
				
				if let stats = presenter.gamificationStats {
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
			VStack(alignment: .leading, spacing: FKSpacing.medium) {
				progressSummary(total: presenter.todayScheduledTaskRows.count)
				if presenter.remainingMinutes > 0 {
					Text(String(localized: .init(
						"home.progress.remaining_time",
						defaultValue: "Time left: ~\(presenter.remainingMinutes) min"
					)))
					.font(.subheadline)
					.foregroundStyle(.secondary)
				}
			}
			.padding(.vertical, FKSpacing.extraSmall)
			.modifier(HomeListEntranceModifier(
				index: EntranceIndex.firstSection.rawValue,
				startedAt: entranceStartedAt
			))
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
	
	@ViewBuilder
	private var taskContent: some View {
		if let task = presenter.nextTask {
			HomeNextTaskView(
				task: task,
				onComplete: { presenter.onCompletionToggled(task) },
				onMoveToTomorrow: { presenter.onMoveToTomorrowTapped(task) },
				onSkip: { presenter.onSkipTaskTapped(task) }
			)
			.disabled(!presenter.areTaskActionsEnabled)
			.modifier(HomeListEntranceModifier(index: EntranceIndex.nextTask.rawValue, startedAt: entranceStartedAt))
		} else if let emptyState = presenter.emptyState {
			emptyStateView(emptyState)
				.modifier(HomeListEntranceModifier(
					index: EntranceIndex.firstSection.rawValue,
					startedAt: entranceStartedAt
				))
		} else if presenter.todayScheduledTaskRows.isNotEmpty {
			VStack(alignment: .leading, spacing: FKSpacing.default) {
				Label("home.completed.title", systemImage: "checkmark.seal.fill")
					.font(.title2.weight(.semibold))
					.foregroundStyle(.green)
				Text("home.completed.subtitle")
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
			.padding(.vertical, FKSpacing.default)
			.accessibilityElement(children: .combine)
			.modifier(HomeListEntranceModifier(index: EntranceIndex.nextTask.rawValue, startedAt: entranceStartedAt))
		}
	}
	
	@ViewBuilder
	private func emptyStateView(_ state: HomeViewPresenter.EmptyState) -> some View {
		switch state {
		case .needsSetup:
			ContentUnavailableView {
				Label("Set up your cleaning plan", systemImage: "house")
			} description: {
				Text("Add rooms and cleaning tasks to get started.")
			} actions: {
				Button("Open Rooms") {
					presenter.onOpenRoomsTapped()
				}
				.buttonStyle(.borderedProminent)
			}
		case .restDay:
			ContentUnavailableView {
				Label("You have the day off!", systemImage: "sun.max")
			} description: {
				Text("Enjoy a well-earned rest.")
			}
		}
	}
	
	private func progressSummary(total: Int) -> some View {
		let completed = presenter.completedTaskCount
		return VStack(alignment: .leading, spacing: FKSpacing.default) {
			ScheduleProgressView(
				completedTaskCount: completed,
				total: total,
				height: Layout.progressBarHeight,
				fillColor: completed == total ? .green : .accentColor
			)
			HStack(alignment: .firstTextBaseline) {
				Text("\(completed) of \(total) completed")
				Spacer(minLength: FKSpacing.default)
				Text(Double(completed) / Double(total), format: .percent.precision(.fractionLength(0)))
					.monospacedDigit()
					.accessibilityHidden(true)
			}
			.font(.subheadline.weight(.medium))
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
		static let progressBarHeight: CGFloat = 12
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
