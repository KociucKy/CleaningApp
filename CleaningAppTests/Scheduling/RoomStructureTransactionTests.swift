import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - RoomStructureTransactionTests

@Suite(.tags(.rooms, .critical))
@MainActor
struct RoomStructureTransactionTests {
    @Test(arguments: [false, true])
    func coordinatorRejectsInvalidChangesWithoutAlteringStoredData(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let coordinator = RoomStructureScheduleCoordinator(
            rooms: fixture.rooms, tasks: fixture.tasks, scheduled: fixture.scheduled,
            completed: CompletedTaskManager(repository: MockCompletedTaskRepository(items: [])),
            skipped: SkippedTaskManager(repository: MockSkippedTaskRepository()),
            scheduler: SchedulingService(), transaction: fixture.transaction
        )
        let beforeRooms = try fixture.rooms.fetchAll()
        let beforeTasks = try fixture.tasks.fetchAll()
        let beforeOccurrences = try fixture.scheduled.fetchAll()
        let missingRoom = Room(name: "Missing", kind: .bedroom)
        var taskInMissingRoom = fixture.task
        taskInMissingRoom.roomId = missingRoom.id

        #expect(throws: CleaningScheduleCoordinatorError.duplicateRoom) {
            try coordinator.apply(.saveRoom(fixture.room), today: Date(), dailyLimit: 30)
        }
        #expect(throws: CleaningScheduleCoordinatorError.roomNotFound) {
            try coordinator.apply(.updateRoom(missingRoom), today: Date(), dailyLimit: 30)
        }
        #expect(throws: CleaningScheduleCoordinatorError.duplicateRoomTask) {
            try coordinator.apply(.saveTask(fixture.task), today: Date(), dailyLimit: 30)
        }
        #expect(throws: CleaningScheduleCoordinatorError.roomNotFound) {
            try coordinator.apply(.saveTask(taskInMissingRoom), today: Date(), dailyLimit: 30)
        }

        #expect(try fixture.rooms.fetchAll() == beforeRooms)
        #expect(try fixture.tasks.fetchAll() == beforeTasks)
        #expect(try fixture.scheduled.fetchAll() == beforeOccurrences)
    }

    @Test(arguments: [false, true])
    func failedTaskCreationDoesNotSaveTaskOrSchedule(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let task = RoomTask(name: "New", roomId: fixture.room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .saveTask(task), deletingOccurrencesFor: [],
                                          schedule: ScheduleMutation(occurrencesToCreate: [fixture.otherOccurrence]))
        }

        #expect(try !fixture.tasks.fetchAll().contains { $0.id == task.id })
        #expect(try Set(fixture.scheduled.fetchAll().map(\.id)) == [fixture.occurrence.id, fixture.otherOccurrence.id])
    }

    @Test(arguments: [false, true])
    func failedRoomChangesDoNotSaveRoomOrSchedule(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let newRoom = Room(name: "New", kind: .bedroom)
        var updatedRoom = fixture.room
        updatedRoom.name = "Changed"
        let duplicate = ScheduleMutation(occurrencesToCreate: [fixture.otherOccurrence])

        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .saveRoom(newRoom), deletingOccurrencesFor: [], schedule: duplicate)
        }
        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .updateRoom(updatedRoom), deletingOccurrencesFor: [],
                                          schedule: duplicate)
        }

        let rooms = try fixture.rooms.fetchAll()
        #expect(!rooms.contains { $0.id == newRoom.id })
        #expect(rooms.first { $0.id == fixture.room.id }?.name == fixture.room.name)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.otherOccurrence.id) != nil)
    }

    @Test(arguments: [false, true])
    func failedTaskDeletionRestoresTaskAndOccurrences(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .deleteTask(fixture.task.id),
                                          deletingOccurrencesFor: [fixture.task.id],
                                          schedule: ScheduleMutation(occurrencesToCreate: [fixture.otherOccurrence]))
        }

        #expect(try fixture.tasks.fetchAll().contains { $0.id == fixture.task.id })
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id) != nil)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.otherOccurrence.id) != nil)
    }

    @Test(arguments: [false, true])
    func failedRoomDeletionRestoresRoomTasksAndOccurrences(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)

        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .deleteRoom(fixture.room.id),
                                          deletingOccurrencesFor: [fixture.task.id],
                                          schedule: ScheduleMutation(occurrencesToCreate: [fixture.otherOccurrence]))
        }

        #expect(try fixture.rooms.fetchAll().contains { $0.id == fixture.room.id })
        #expect(try fixture.tasks.fetchAll().contains { $0.id == fixture.task.id })
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id) != nil)
    }

    @Test func pendingContextChangesAreNotCommittedOrRolledBack() throws {
        let fixture = try Fixture(useSwiftData: true)
        let container = try #require(fixture.container)
        let roomID = fixture.room.id
        let descriptor = FetchDescriptor<RoomEntity>(predicate: #Predicate { $0.id == roomID })
        let room = try #require(try container.mainContext.fetch(descriptor).first)
        room.name = "Unsaved"

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try fixture.transaction.apply(change: .deleteRoom(fixture.room.id),
                                          deletingOccurrencesFor: [fixture.task.id], schedule: ScheduleMutation())
        }

        #expect(container.mainContext.hasChanges)
        #expect(room.name == "Unsaved")
        container.mainContext.rollback()
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id) != nil)
    }

    @Test(arguments: [false, true])
    func successfulRoomDeletionUpdatesTheVisibleStores(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        try fixture.transaction.apply(change: .deleteRoom(fixture.room.id),
                                      deletingOccurrencesFor: [fixture.task.id], schedule: ScheduleMutation())

        #expect(try !fixture.rooms.fetchAll().contains { $0.id == fixture.room.id })
        #expect(try !fixture.tasks.fetchAll().contains { $0.id == fixture.task.id })
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id) == nil)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.otherOccurrence.id) != nil)
    }

    @Test(arguments: [false, true])
    func successfulRoomUpdateAndScheduleUpdateAreVisibleImmediately(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let room = Room(id: fixture.room.id, name: "Updated kitchen", kind: .customRoom, isCustom: true,
                        customIcon: "sparkles", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        var occurrence = fixture.occurrence
        occurrence.status = .postponed

        try fixture.transaction.apply(change: .updateRoom(room), deletingOccurrencesFor: [],
                                      schedule: ScheduleMutation(occurrencesToUpdate: [occurrence]))

        #expect(try fixture.rooms.fetchAll().first { $0.id == room.id } == room)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .postponed)
    }

    @Test(arguments: [false, true])
    func successfulTaskDeletionKeepsTheRoomAndUnrelatedOccurrences(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)

        try fixture.transaction.apply(change: .deleteTask(fixture.task.id),
                                      deletingOccurrencesFor: [fixture.task.id], schedule: ScheduleMutation())

        #expect(try fixture.rooms.fetchAll().contains { $0.id == fixture.room.id })
        #expect(try !fixture.tasks.fetchAll().contains { $0.id == fixture.task.id })
        #expect(try fixture.scheduled.fetchSingle(for: fixture.occurrence.id) == nil)
        #expect(try fixture.scheduled.fetchSingle(for: fixture.otherOccurrence.id) != nil)
    }

    @Test(arguments: [false, true])
    func deletingMissingRoomOrTaskIsANoOp(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let roomsBefore = try fixture.rooms.fetchAll()
        let tasksBefore = try fixture.tasks.fetchAll()
        let occurrencesBefore = try fixture.scheduled.fetchAll()

        try fixture.transaction.apply(change: .deleteRoom(UUID()), deletingOccurrencesFor: [],
                                      schedule: ScheduleMutation())
        try fixture.transaction.apply(change: .deleteTask(UUID()), deletingOccurrencesFor: [],
                                      schedule: ScheduleMutation())

        #expect(try fixture.rooms.fetchAll() == roomsBefore)
        #expect(try fixture.tasks.fetchAll() == tasksBefore)
        #expect(try fixture.scheduled.fetchAll() == occurrencesBefore)
    }

    @Test(arguments: [false, true])
    func successfulTaskCreationAndScheduleCreationAreVisibleImmediately(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let task = RoomTask(name: "New", roomId: fixture.room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)
        let occurrence = ScheduledTask(taskId: task.id, scheduledDate: Date())

        try fixture.transaction.apply(change: .saveTask(task), deletingOccurrencesFor: [],
                                      schedule: ScheduleMutation(occurrencesToCreate: [occurrence]))

        #expect(try fixture.tasks.fetchAll().contains { $0.id == task.id })
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.taskId == task.id)
    }

    @Test func largeScheduleMutationsAreAppliedAndDuplicatesRollBackAcrossBatches() throws {
        let fixture = try Fixture(useSwiftData: true)
        let occurrences = (0 ..< 450).map { _ in ScheduledTask(taskId: fixture.task.id, scheduledDate: Date()) }
        try fixture.scheduled.apply(ScheduleMutation(occurrencesToCreate: occurrences))
        let updates = occurrences.map { occurrence in
            var updated = occurrence
            updated.status = .postponed
            return updated
        }
        try fixture.scheduled.apply(ScheduleMutation(occurrencesToUpdate: updates))
        #expect(try fixture.scheduled.fetchAll().filter { $0.status == .postponed }.count == 450)

        let newRoom = Room(name: "Uncommitted", kind: .bedroom)
        let newOccurrences = (0 ..< 220).map { _ in ScheduledTask(taskId: fixture.task.id, scheduledDate: Date()) }
        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .saveRoom(newRoom), deletingOccurrencesFor: [],
                                          schedule: ScheduleMutation(
                                              occurrencesToCreate: newOccurrences + [occurrences[400]]
                                          ))
        }
        #expect(try !fixture.rooms.fetchAll().contains { $0.id == newRoom.id })
        #expect(try fixture.scheduled.fetchAll().count == 452)
        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try fixture.transaction.apply(change: .saveRoom(newRoom), deletingOccurrencesFor: [],
                                          schedule: ScheduleMutation(
                                              occurrencesToCreate: [newOccurrences[0], newOccurrences[0]]
                                          ))
        }
        #expect(try !fixture.rooms.fetchAll().contains { $0.id == newRoom.id })
        #expect(try fixture.scheduled.fetchAll().count == 452)
    }

    @MainActor
    private struct Fixture {
        let container: ModelContainer?
        let rooms: RoomManager
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let transaction: RoomPlanTransactionManager
        let room: Room
        let task: RoomTask
        let occurrence: ScheduledTask
        let otherOccurrence: ScheduledTask

        init(useSwiftData: Bool) throws {
            let roomRepository: any RoomRepository
            let taskRepository: any RoomTaskRepository
            let scheduledRepository: any ScheduledTaskRepository
            if useSwiftData {
                let container = try ModelContainer(
                    for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true)
                )
                self.container = container
                roomRepository = SwiftDataRoomRepository(container: container)
                taskRepository = SwiftDataRoomTaskRepository(container: container)
                scheduledRepository = SwiftDataScheduledTaskRepository(container: container)
                transaction = RoomPlanTransactionManager(repository: SwiftDataRoomPlanTransactionRepository(
                    container: container
                ))
            } else {
                container = nil
                let rooms = MockRoomRepository(items: [])
                let tasks = MockRoomTaskRepository(items: [])
                let scheduled = MockScheduledTaskRepository()
                roomRepository = rooms
                taskRepository = tasks
                scheduledRepository = scheduled
                transaction = RoomPlanTransactionManager(repository: MockRoomPlanTransactionRepository(
                    rooms: rooms, tasks: tasks, scheduled: scheduled
                ))
            }
            rooms = RoomManager(repository: roomRepository)
            tasks = RoomTaskManager(taskRepository: taskRepository, roomRepository: roomRepository)
            scheduled = ScheduledTaskManager(repository: scheduledRepository)
            room = Room(name: "Kitchen", kind: .kitchen)
            let otherRoom = Room(name: "Office", kind: .office)
            task = RoomTask(name: "Counters", roomId: room.id, frequency: .daily,
                            estimatedDuration: .fifteenMinutes)
            let otherTask = RoomTask(name: "Desk", roomId: otherRoom.id, frequency: .daily,
                                     estimatedDuration: .fifteenMinutes)
            occurrence = ScheduledTask(taskId: task.id, scheduledDate: Date())
            otherOccurrence = ScheduledTask(taskId: otherTask.id, scheduledDate: Date())
            try rooms.save(room)
            try rooms.save(otherRoom)
            try tasks.save(task)
            try tasks.save(otherTask)
            try scheduled.save(occurrence)
            try scheduled.save(otherOccurrence)
        }
    }
}
