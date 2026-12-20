import NavigationKit
import SwiftUI

@MainActor
struct SettingsView: View {
	// MARK: - Properties

	@State var presenter: SettingsPresenter

	// MARK: - Body

	var body: some View {
		Form {
			Section {
				if presenter.scheduleLimitLoadFailed {
					Text("settings.schedule.load_failed")
					Button("settings.schedule.retry", action: presenter.fetchSettings)
				} else if presenter.hasLoadedScheduleLimit {
					Stepper(
						"Daily limit: \(presenter.dailyScheduleLimit) min",
						value: Binding(
							get: { presenter.dailyScheduleLimit },
							set: presenter.updateDailyScheduleLimit
						),
						in: 5 ... 120,
						step: 5
					)
				}
			} header: {
				Text("Schedule")
			} footer: {
				Text("settings.schedule.preserved_tasks")
			}
		}
			.navigationTitle("settings.nav_title")
			.toolbarTitleDisplayMode(.inlineLarge)
			.onAppear(perform: presenter.fetchSettings)
	}
}

// MARK: - Preview

#Preview {
	let container = DevPreview.shared.container
	let builder = CoreBuilder(interactor: CoreInteractor(container: container))

	return RouterView { router in
		builder.settingsView(router: router)
	}
}
