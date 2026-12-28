import Foundation
import DeviceKitUI
import LocalNotificationKitDebugUI
import NavigationKit
import ReviewKit
import SwiftUI
import UserDefaultsKitUI

typealias RouterView = NavigationKit.RouterView

// MARK: - CoreBuilder

@MainActor
struct CoreBuilder: Builder {
	// MARK: - Properties

	private let interactor: CoreInteractor
	let tabBarSelection: TabBarSelection

	// MARK: - Init

	init(interactor: CoreInteractor) {
		self.interactor = interactor
		tabBarSelection = TabBarSelection()
	}

	// MARK: - Builder

	func build() -> AnyView {
		tabBarView().any()
	}

	func buildAppView<OnboardingView: View>(
		showOnboarding: Bool,
		@ViewBuilder onboardingView: @escaping () -> OnboardingView
	) -> some View {
		AppViewBuilder(
			showOnboarding: showOnboarding,
			mainView: build,
			onboardingView: onboardingView
		)
		.modifier(
			ScheduleFreshStartModifier(
				presenter: ScheduleFreshStartPresenter(interactor: interactor),
				showOnboarding: showOnboarding
			) { onFinish in
				scheduleFreshStartSheetView(onFinish: onFinish)
			}
		)
	}

	// MARK: - Schedule Fresh Start Sheet

	func scheduleFreshStartSheetView(onFinish: @escaping (Date) -> Void) -> some View {
		ScheduleFreshStartView(
			presenter: ScheduleFreshStartSheetPresenter(interactor: interactor, onFinish: onFinish)
		)
	}

	// MARK: - Tab Bar

	func tabBarView() -> some View {
		TabBarView(
			selection: tabBarSelection,
			tabs: [
				TabBarScreen(
					title: String(localized: "tab.home"),
					systemImage: "square.grid.2x2.fill",
					minimizeBehavior: .onScrollDown,
					screen: {
						RouterView { router in
							homeView(router: router)
						}
						.any()
					}
				),
				TabBarScreen(
					title: String(localized: "tab.schedule"),
					systemImage: "calendar.badge",
					screen: {
						RouterView { router in
							scheduleView(router: router)
						}
						.any()
					}
				),
				TabBarScreen(
					title: String(localized: "tab.rooms"),
					systemImage: "house.fill",
					screen: {
						RouterView { router in
							roomsView(router: router)
						}
						.any()
					}
				),
				TabBarScreen(
					title: String(localized: "tab.settings"),
					systemImage: "gearshape.fill",
					screen: {
						RouterView { router in
							settingsView(router: router)
						}
						.any()
					}
				)
			]
		)
		.modifier(HomeCompletionCelebrationModifier())
	}

	// MARK: - Tab Views

	func homeView(router: Router) -> some View {
		HomeView(
			presenter: HomeViewPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self)
			)
		)
	}

	func scheduleView(router: Router) -> some View {
		ScheduleView(
			presenter: SchedulePresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self)
			)
		)
	}

	func scheduleTaskRescheduleView(
		task: ScheduleTaskRow,
		onReschedule: @escaping (Date) -> String?
	) -> some View {
		ScheduleTaskRescheduleView(task: task, onReschedule: onReschedule)
	}

	func roomsView(router: Router) -> some View {
		RoomsView(
			presenter: RoomsPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self)
			)
		)
	}

	func roomsDetailsView(router: Router, room: Room) -> some View {
		RoomsDetailsView(
			presenter: RoomsDetailsPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self),
				room: room
			)
		)
	}

	func roomsDetailsTaskCompletionView(
		router: Router,
		props: RoomsDetailsTaskCompletionProps
	) -> some View {
		RoomsDetailsTaskCompletionView(
			presenter: RoomsDetailsTaskCompletionPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self)
			),
			props: props
		)
	}

	func activityLogView(router: Router, room: Room) -> some View {
		ActivityLogView(
			presenter: ActivityLogPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self),
					room: room
			)
		)
	}

	func activityLogEditView(router: Router, completedTask: CompletedTask) -> some View {
		ActivityLogEditView(
			presenter: ActivityLogEditPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self),
				completedTask: completedTask
			)
		)
	}

	func settingsView(router: Router) -> some View {
		SettingsView(
			presenter: SettingsPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self)
			)
		)
	}

	func devSettingsView(router: Router) -> some View {
		DevSettingsView(
			presenter: DevSettingsPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self)
			)
		)
	}

	func userDefaultsDebugView() -> some View {
		UserDefaultsDevSettingsView(entries: [.bool(.init("showOnboarding", defaultValue: false), label: "showOnboarding")])
	}

	func reviewKitDebugView() -> some View {
		#if DEBUG
			ReviewKitDebugView()
		#else
			EmptyView()
		#endif
	}

	func localNotificationsDebugView() -> some View {
		NotificationDebugView()
	}

	func deviceDebugView() -> some View {
		DeviceInfoView()
	}

	// MARK: - Custom Room Sheet (Rooms Context)

	func customRoomSheetView(
		router: Router,
		room: Room? = nil,
		onRoomSaved: ((Room) -> Void)? = nil
	) -> some View {
		CustomRoomSheetView(
			presenter: CustomRoomSheetPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self),
				room: room,
				onRoomSaved: onRoomSaved
			)
		)
	}

	// MARK: - Custom Task Sheet

	func customTaskSheetView(
		router: Router,
		roomId: UUID,
		task: RoomTask?,
		onTaskSaved: @escaping (RoomTask) -> Void
	) -> some View {
		CustomTaskSheetView(
			presenter: AddCustomTaskSheetPresenter(
				interactor: interactor,
				router: CoreRouter(router: router, builder: self),
				roomId: roomId,
				task: task,
				onTaskSaved: onTaskSaved
			)
		)
	}

	func iconPickerView(
		sheetRouter: CoreRouter,
		roomName: String,
		room: Room?,
		onRoomSaved: ((Room) -> Void)?
	) -> some View {
		IconPickerView(
			presenter: IconPickerPresenter(
				interactor: interactor,
				router: sheetRouter,
				roomName: roomName,
				room: room,
				onRoomSaved: onRoomSaved
			)
		)
	}
}
