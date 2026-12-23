import NavigationKit
import SwiftUI

// MARK: - HomeView

@MainActor
struct HomeView: View {
	// MARK: - Properties

	@State private var presenter: HomeViewPresenter
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.tabBarSelection) private var selectedTab

	// MARK: - Init

	init(presenter: HomeViewPresenter) {
		_presenter = State(initialValue: presenter)
	}

	// MARK: - Body

	var body: some View {
		List {
			Section {
				VStack(alignment: .leading, spacing: 4) {
					Text(presenter.today, format: .dateTime.weekday(.wide).month(.wide).day())
						.font(.title2.weight(.semibold))
						.accessibilityAddTraits(.isHeader)
					Text("Estimated time: ~\(presenter.todayEstimatedMinutes) min")
						.font(.subheadline)
						.foregroundStyle(.secondary)
				}
				.padding(.vertical, 4)
			}

			Section {
				ForEach(presenter.todayScheduledTaskRows) { row in
					HomeScheduledTaskRowView(row: row)
				}
			}
		}
		.navigationTitle("home.nav_title")
		.toolbarTitleDisplayMode(.inlineLarge)
		.onAppear { presenter.fetchAllRooms() }
		.onChange(of: scenePhase) { _, phase in
			if phase == .active, isSelectedTab {
				presenter.fetchAllRooms()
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
				presenter.fetchAllRooms()
			}
		}
		.onChange(of: presenter.onboardingCompletionToken) { _, _ in
			presenter.fetchAllRooms()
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
