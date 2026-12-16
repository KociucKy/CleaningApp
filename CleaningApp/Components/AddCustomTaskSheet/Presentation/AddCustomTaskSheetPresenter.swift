import Foundation
import SwiftUI

// MARK: - AddCustomTaskSheetPresenter

@Observable
@MainActor
final class AddCustomTaskSheetPresenter {
    // MARK: - Properties

    private let interactor: any AddCustomTaskSheetInteractor
    private let router: any AddCustomTaskSheetRouter
    private let roomId: UUID
    private let task: RoomTask?
    private let onTaskSaved: (RoomTask) -> Void

    var taskName = ""
    var selectedFrequency: Frequency = .timesPerWeek(1)
    var selectedDuration: TaskDuration = .fiveMinutes

    var isEditing: Bool {
        task != nil
    }

    var isTaskNameValid: Bool {
        !taskName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - Init

    init(
        interactor: any AddCustomTaskSheetInteractor,
        router: any AddCustomTaskSheetRouter,
        roomId: UUID,
        task: RoomTask?,
        onTaskSaved: @escaping (RoomTask) -> Void
    ) {
        self.interactor = interactor
        self.router = router
        self.roomId = roomId
        self.task = task
        self.onTaskSaved = onTaskSaved
        self.taskName = task?.name ?? ""
        self.selectedFrequency = (task?.frequency ?? .timesPerWeek(1)).canonicalized
        self.selectedDuration = task?.estimatedDuration ?? .fiveMinutes
    }

    // MARK: - Actions

    func onCancelButtonPressed() {
        router.dismissScreen()
    }

    func onSaveButtonPressed() {
        guard isTaskNameValid else { return }

        let updatedTask = RoomTask(
            id: task?.id ?? UUID(),
            name: taskName.trimmingCharacters(in: .whitespaces),
            roomId: roomId,
            frequency: selectedFrequency,
            estimatedDuration: selectedDuration,
            learnedDuration: task?.learnedDuration,
            createdAt: task?.createdAt ?? Date()
        )

        do {
            if task == nil {
                try interactor.saveRoomTask(updatedTask)
            } else {
                try interactor.updateRoomTask(updatedTask)
            }
            onTaskSaved(updatedTask)
            router.dismissScreen()
        } catch {
            router.showError(message: String(localized: .init(
                "task.schedule.update_failed", defaultValue: "The task could not be saved. Please try again."
            )))
        }
    }
}
