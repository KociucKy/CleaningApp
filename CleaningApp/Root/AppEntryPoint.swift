import SwiftUI

@main
struct AppEntryPoint: App {
	// MARK: - Properties

	@UIApplicationDelegateAdaptor(AppDelegate.self) var delegate

	// MARK: - Body

	var body: some Scene {
		WindowGroup {
			delegate.builder.buildAppView(showOnboarding: delegate.appState.showOnboarding) {
				delegate.onboardingBuilder.build()
			}
		}
	}
}
