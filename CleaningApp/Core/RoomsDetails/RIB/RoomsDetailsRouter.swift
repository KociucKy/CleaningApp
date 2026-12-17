import Foundation
import NavigationKit
import SwiftUI

@MainActor
protocol RoomsDetailsRouter {
	func dismissScreen()
	func showAlert(_ option: AlertType, title: String, subtitle: String?, buttons: (@MainActor @Sendable () -> AnyView)?)
	func dismissAlert()
	func showError(message: String)
	func presentRoomsDetailsTaskCompletionSheet(
		props: RoomsDetailsTaskCompletionProps,
		onDismiss: (() -> Void)?
	)
	func presentCustomRoomSheet(
		room: Room,
		onRoomSaved: @escaping (Room) -> Void
	)
	func presentIconPicker(
		room: Room,
		onRoomSaved: @escaping (Room) -> Void
	)
	func presentCustomTaskSheet(
		roomId: UUID,
		task: RoomTask?,
		onTaskSaved: @escaping (RoomTask) -> Void
	)

	func presentActivityLogView(room: Room, onDismiss: (() -> Void)?)
}

extension CoreRouter: RoomsDetailsRouter {}
