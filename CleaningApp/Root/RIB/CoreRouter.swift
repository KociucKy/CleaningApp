import Foundation
import NavigationKit
import SwiftUI

// MARK: - CoreRouter

@MainActor
struct CoreRouter {
	// MARK: - Properties

	let router: Router
	let builder: CoreBuilder

	// MARK: - Core Navigation

	func dismissScreen() {
		router.dismissScreen()
	}

	func popToRoot() {
		router.popToRoot()
	}

	func dismissToRoot() {
		router.dismissToRoot()
	}

	func dismissModal() {
		router.dismissModal()
	}

	func dismissAlert() {
		router.dismissAlert()
	}

	func showAlert(_ option: AlertType, title: String, subtitle: String?, buttons: (@MainActor @Sendable () -> AnyView)?) {
		router.showAlert(
			option,
			title: title,
			subtitle: subtitle,
				buttons: buttons
		)
	}

	func showAlert(error: Error) {
		router.showAlert(
			.alert,
			title: "Error",
			subtitle: error.localizedDescription,
			buttons: nil
		)
	}

	// MARK: - Dev Settings

	func presentDevSettings() {
		#if DEV || MOCK
			let onDismiss = { NotificationCenter.default.post(name: .devSettingsDidDismiss, object: nil) }
		#else
			let onDismiss: (() -> Void)? = nil
		#endif
		router.showScreen(.sheet, onDismiss: onDismiss) { router in
			builder.devSettingsView(router: router)
		}
	}

	func presentReviewKitDebugView() {
		router.showScreen(.push, onDismiss: nil) { _ in
			builder.reviewKitDebugView()
		}
	}

	func presentUserDefaultsDebugView() {
		router.showScreen(.push, onDismiss: nil) { _ in
			builder.userDefaultsDebugView()
		}
	}

	func presentLocalNotificationDebugView() {
		router.showScreen(.push, onDismiss: nil) { _ in
			builder.localNotificationsDebugView()
		}
	}

	func presentDeviceDebugView() {
		router.showScreen(.push, onDismiss: nil) { _ in
			builder.deviceDebugView()
		}
	}

	// MARK: - Home

	func showRooms() {
		builder.tabBarSelection.selectedTabID = String(localized: "tab.rooms")
	}

	func showSchedule() {
		builder.tabBarSelection.selectedTabID = String(localized: "tab.schedule")
	}

	// MARK: - Schedule

	func presentScheduleTaskRescheduleSheet(
		task: ScheduleTaskRow,
		onReschedule: @escaping (Date) -> String?
	) {
		router.showScreen(.sheet, onDismiss: nil) { _ in
			builder.scheduleTaskRescheduleView(task: task, onReschedule: onReschedule)
		}
	}

	// MARK: - Rooms

	func presentAddCustomRoomSheet(onDismiss: (() -> Void)?) {
		router.showScreen(
			.sheet,
			onDismiss: onDismiss
		) { router in
			builder.customRoomSheetView(router: router, room: nil, onRoomSaved: nil)
		}
	}

	func presentCustomRoomSheet(
		room: Room,
		onRoomSaved: @escaping (Room) -> Void
	) {
		router.showScreen(
			.sheet,
			onDismiss: nil
		) { router in
			builder.customRoomSheetView(
				router: router,
				room: room,
				onRoomSaved: onRoomSaved
			)
		}
	}

	func presentRoomsDetailsView(room: Room, namespace: Namespace.ID) {
		router.showScreen(.zoom(sourceID: room.id, namespace: namespace), onDismiss: nil) { router in
			builder.roomsDetailsView(router: router, room: room)
		}
	}

	func presentRoomsDetailsTaskCompletionSheet(
		props: RoomsDetailsTaskCompletionProps,
		onDismiss: (() -> Void)?
	) {
		router.showScreen(.sheet, onDismiss: onDismiss) { router in
			builder.roomsDetailsTaskCompletionView(router: router, props: props)
		}
	}

	func presentActivityLogView(room: Room, onDismiss: (() -> Void)?) {
		router.showScreen(.sheet, onDismiss: onDismiss) { router in
			builder.activityLogView(router: router, room: room)
		}
	}

	func presentActivityLogEditView(
		completedTask: CompletedTask,
		onDismiss: (() -> Void)?
	) {
		router.showScreen(.sheet, onDismiss: onDismiss) { router in
			builder.activityLogEditView(router: router, completedTask: completedTask)
		}
	}

	func presentIconPicker(
		room: Room,
		onRoomSaved: @escaping (Room) -> Void
	) {
		router.showScreen(.sheet, onDismiss: nil) { router in
			builder.iconPickerView(
				sheetRouter: CoreRouter(router: router, builder: builder),
				roomName: room.name,
				room: room,
				onRoomSaved: onRoomSaved
			)
		}
	}

	func presentCustomTaskSheet(
		roomId: UUID,
		task: RoomTask?,
		onTaskSaved: @escaping (RoomTask) -> Void
	) {
		router.showScreen(.sheet, onDismiss: nil) { router in
			builder.customTaskSheetView(
				router: router,
				roomId: roomId,
				task: task,
				onTaskSaved: onTaskSaved
			)
		}
	}
}
