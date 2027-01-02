#if DEBUG || DEV || MOCK
    import Foundation

    // MARK: - HomePreviewData

    @MainActor
    enum HomePreviewData {
        // MARK: - Types

        enum Scenario {
            case setupNeeded
            case roomsWithoutTasks
            case restDay
            case firstTask
            case inProgress
            case lastTask
            case manyTasks
            case allCompleted
            case activityHistory
            case scheduleError
            case activityUnavailable
        }

        // MARK: - Builder

        static func builder(for scenario: Scenario) -> CoreBuilder {
            CoreBuilder(interactor: interactor(for: scenario))
        }

        static func interactor(for scenario: Scenario) -> CoreInteractor {
            let calendar = Calendar.current
            let now = Date()
            let today = calendar.startOfDay(for: now)
            let rooms = makeRooms(for: scenario)
            let tasks = makeTasks(for: scenario, rooms: rooms, today: today, calendar: calendar)
            let history = MockCompletedTaskRepository(items: [])
            let roomRepository = MockRoomRepository(
                items: rooms,
                error: scenario == .scheduleError ? previewError : nil
            )
            let preview = DevPreview(
                roomRepository: roomRepository,
                taskRepository: MockRoomTaskRepository(items: tasks),
                completedRepository: history
            )

            do {
                try seed(tasks: tasks, scenario: scenario, preview: preview, today: today, calendar: calendar)
            } catch {
                assertionFailure("Could not seed Home preview: \(error)")
            }

            let container = preview.container
            if scenario == .activityUnavailable {
                // Keep schedule reads healthy while the activity history read fails.
                container.register(
                    CompletedTaskManager.self,
                    service: CompletedTaskManager(repository: MockCompletedTaskRepository(items: [], error: previewError))
                )
            }
            return CoreInteractor(container: container)
        }

        // MARK: - Fixtures

        private static var previewError: NSError {
            NSError(domain: "HomePreview", code: 404)
        }

        private static func makeRooms(for scenario: Scenario) -> [RoomEntity] {
            switch scenario {
            case .setupNeeded, .scheduleError:
                []
            case .roomsWithoutTasks, .restDay, .firstTask:
                [RoomEntity(name: "Kitchen", icon: RoomType.kitchen.rawValue)]
            case .inProgress, .lastTask, .allCompleted, .activityHistory, .activityUnavailable:
                [
                    RoomEntity(name: "Kitchen", icon: RoomType.kitchen.rawValue),
                    RoomEntity(name: "Living Room", icon: RoomType.livingRoom.rawValue),
                    RoomEntity(name: "Bathroom", icon: RoomType.bathroom.rawValue)
                ]
            case .manyTasks:
                [
                    RoomEntity(
                        name: "Upstairs living and dining room",
                        icon: RoomType.customRoom.rawValue,
                        isCustom: true,
                        customIcon: "sofa"
                    ),
                    RoomEntity(name: "Kitchen", icon: RoomType.kitchen.rawValue),
                    RoomEntity(name: "Bathroom", icon: RoomType.bathroom.rawValue)
                ]
            }
        }

        private static func makeTasks(
            for scenario: Scenario, rooms: [RoomEntity], today: Date, calendar: Calendar
        ) -> [RoomTaskEntity] {
            let names: [(String, Int, Int)] = switch scenario {
            case .setupNeeded, .roomsWithoutTasks, .scheduleError:
                []
            case .restDay:
                [("Clean the oven", 0, 30)]
            case .firstTask:
                [("Wipe the counters", 0, 10)]
            case .inProgress, .lastTask, .allCompleted, .activityUnavailable:
                [("Wipe the counters", 0, 10), ("Vacuum the floor", 1, 15), ("Clean the sink", 2, 5)]
            case .manyTasks:
                [
                    ("Wipe the counters", 1, 5), ("Clean the sink", 1, 5), ("Empty the bin", 1, 5),
                    ("Clean the mirror", 2, 5),
                    ("Clean the window frames and the windowsill behind the dining table", 0, 10),
                    ("Vacuum the rug", 0, 5), ("Dust the shelves", 0, 5), ("Wipe the table", 0, 5),
                    ("Clean the hob", 1, 5), ("Wipe the tap", 2, 5),
                    ("Scrub the shower", 2, 5), ("Mop the floor", 2, 5)
                ]
            case .activityHistory:
                [
                    ("Wipe the counters", 0, 10), ("Vacuum the floor", 1, 15), ("Clean the sink", 2, 5),
                    ("Empty the dishwasher", 0, 5), ("Dust the shelves", 1, 10), ("Scrub the shower", 2, 20)
                ]
            }

            let createdAt = calendar.date(byAdding: .day, value: -400, to: today) ?? today
            let frequency: Frequency = scenario == .restDay ? .everyXDays(7) : .daily
            return names.map { name, roomIndex, duration in
                RoomTaskEntity(
                    name: name,
                    room: rooms[roomIndex],
                    frequencyEncoded: FrequencyEncoder().encode(frequency),
                    estimatedDuration: duration,
                    createdAt: createdAt
                )
            }
        }

        private static func seed(
            tasks: [RoomTaskEntity], scenario: Scenario, preview: DevPreview, today: Date, calendar: Calendar
        ) throws {
            guard !tasks.isEmpty else { return }
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            let completedCount = switch scenario {
            case .restDay:
                0
            case .inProgress, .activityUnavailable:
                1
            case .lastTask:
                2
            case .manyTasks:
                4
            case .allCompleted, .activityHistory:
                3
            default:
                0
            }

            for (index, task) in tasks.enumerated() {
                if scenario != .restDay {
                    let occurrence = ScheduledTask(
                        taskId: task.id, scheduledDate: today, status: index < completedCount ? .completed : .planned
                    )
                    try preview.scheduledTaskManager.save(occurrence)
                    if index < completedCount {
                        try preview.completedTaskManager.save(CompletedTask(
                            taskId: task.id, roomId: task.room?.id, roomName: task.room?.name,
                            taskName: task.name, scheduledTaskId: occurrence.id, completedAt: today
                        ))
                    }
                }
                if scenario == .restDay || scenario == .allCompleted {
                    try preview.scheduledTaskManager.save(ScheduledTask(taskId: task.id, scheduledDate: tomorrow))
                }
            }

            guard scenario == .activityHistory else { return }
            // Include quiet days, a recent streak, and older activity across rooms.
            for offset in 1 ... 365 {
                guard offset < 7 || offset.isMultiple(of: 3) || (20 ... 30).contains(offset),
                      let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
                let count = offset.isMultiple(of: 4) ? 3 : (offset.isMultiple(of: 2) ? 2 : 1)
                for index in 0 ..< count {
                    let task = tasks[(offset + index) % tasks.count]
                    try preview.completedTaskManager.save(CompletedTask(
                        taskId: task.id, roomId: task.room?.id, roomName: task.room?.name,
                        taskName: task.name, completedAt: day
                    ))
                }
            }
        }
    }
#endif
