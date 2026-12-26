import NavigationKit
import SwiftUI
import FulhamKit

// MARK: - HomeView

@MainActor
struct HomeView: View {
	// MARK: - Properties

	@State private var presenter: HomeViewPresenter
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.tabBarSelection) private var selectedTab
	@Environment(\.tabBarSelectionBinding) private var tabBarSelectionBinding

	// MARK: - Init

	init(presenter: HomeViewPresenter) {
		_presenter = State(initialValue: presenter)
	}

	// MARK: - Body

	var body: some View {
		List {
			if !presenter.todayScheduledTaskRows.isEmpty {
				Section("home.progress.title") {
					VStack(alignment: .leading, spacing: 12) {
						progressSummary(total: presenter.todayScheduledTaskRows.count)
						Text("Estimated time: ~\(presenter.todayEstimatedMinutes) min")
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
					.padding(.vertical, 4)
				}
			}

			Section("home.tasks.title") {
				if let emptyState = presenter.emptyState {
					emptyStateView(emptyState)
				}
				ForEach(presenter.todayScheduledTaskRows) { row in
					HomeScheduledTaskRowView(row: row) {
						presenter.onCompletionToggled(row)
					}
					.swipeActions(edge: .trailing, allowsFullSwipe: false) {
						if !row.isCompleted {
							Button("Move to tomorrow", systemImage: "calendar.badge.clock") {
								presenter.onMoveToTomorrowTapped(row)
							}
							.tint(.accentColor)
							Button("schedule.action.skip", systemImage: "arrowshape.turn.up.right") {
								presenter.onSkipTaskTapped(row)
							}
							.tint(.orange)
						}
					}
				}
			}

			Section("home.activity.title") {
				if let stats = presenter.gamificationStats {
					HomeActivityHeatmapView(activityData: stats.activityData)
						.padding(.vertical, 6)
				} else if presenter.isActivityUnavailable {
					Text("home.activity.unavailable")
						.foregroundStyle(.secondary)
				} else {
					ProgressView()
				}
			}

			if let stats = presenter.gamificationStats {
				Section("home.activity.summary_title") {
					HomeActivityView(stats: stats)
						.removeListRowFormatting()
				}
			}
		}
		.navigationTitle(Text(presenter.today, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()))
		.toolbarTitleDisplayMode(.inlineLarge)
		.scrollEdgeEffectStyle(.soft, for: .top)
		.onAppear { presenter.refreshToday() }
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
			if scenePhase == .active, isSelectedTab {
				presenter.refreshIfScheduleChanged()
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

	@ViewBuilder
	private func emptyStateView(_ state: HomeViewPresenter.EmptyState) -> some View {
		switch state {
		case .needsSetup:
			ContentUnavailableView {
				Label("Set up your cleaning plan", systemImage: "house")
			} description: {
				Text("Add rooms and cleaning tasks to get started.")
			} actions: {
				if let tabBarSelectionBinding {
					Button("Open Rooms") {
						tabBarSelectionBinding.wrappedValue = String(localized: "tab.rooms")
					}
					.buttonStyle(.borderedProminent)
				}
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
		return VStack(alignment: .leading, spacing: 8) {
			ScheduleProgressView(
				completedTaskCount: completed,
				total: total,
				height: 12,
				fillColor: completed == total ? .green : .accentColor
			)
			HStack(alignment: .firstTextBaseline) {
				Text("\(completed) of \(total) completed")
				Spacer(minLength: 8)
				Text(Double(completed) / Double(total), format: .percent.precision(.fractionLength(0)))
					.monospacedDigit()
					.accessibilityHidden(true)
			}
			.font(.subheadline.weight(.medium))
		}
	}

	private var isSelectedTab: Bool {
		selectedTab.map { $0 == String(localized: "tab.home") } ?? true
	}
}

// MARK: - Preview

#Preview {
	let container = DevPreview.shared.container
	let builder = CoreBuilder(interactor: CoreInteractor(container: container))

	return RouterView { router in
		builder.homeView(router: router)
	}
}

#Preview("Setup needed") {
	let preview = DevPreview(
		roomRepository: MockRoomRepository(items: []),
		taskRepository: MockRoomTaskRepository(items: [])
	)
	let builder = CoreBuilder(interactor: CoreInteractor(container: preview.container))
	return builder.tabBarView()
}
