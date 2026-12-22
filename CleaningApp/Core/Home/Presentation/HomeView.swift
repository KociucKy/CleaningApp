import NavigationKit
import SwiftUI

struct HomeView: View {
	// MARK: - Properties

	@State var presenter: HomeViewPresenter
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.tabBarSelection) private var selectedTab

	// MARK: - Body

	var body: some View {
		List {
			Section {
				Text(String.localizedStringWithFormat(String(localized: "home.rooms_count"), Int64(presenter.rooms.count)))
				Text("Tasks: \(presenter.tasks.count)")
			}

			Section("Scheduled") {
				ForEach(presenter.plannedScheduledTaskRows) { row in
					HomeScheduledTaskRowView(row: row)
				}
			}

			Section("Backlog") {
				ForEach(presenter.backlogScheduledTaskRows) { row in
					HomeScheduledTaskRowView(row: row)
				}
			}
		}
		.navigationTitle("home.nav_title")
		.toolbarTitleDisplayMode(.inlineLarge)
		.onAppear { presenter.fetchAllRooms() }
		.onChange(of: scenePhase) { _, phase in
			if phase == .active, isSelectedTab { presenter.fetchAllRooms() }
		}
		.onChange(of: presenter.scheduleRevision) { _, _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshIfScheduleChanged() }
		}
		.onChange(of: selectedTab) { _, _ in
			if scenePhase == .active, isSelectedTab { presenter.refreshIfScheduleChanged() }
		}
		.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
			if scenePhase == .active, isSelectedTab { presenter.fetchAllRooms() }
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
