import Foundation
import SwiftData
import Testing
@testable import CleaningApp

// MARK: - TaskScheduleUpdateTests

@Suite(.tags(.home, .critical))
@MainActor
struct TaskScheduleUpdateTests {
    @Test(arguments: [false, true])
    func frequencyEditReplansAndPersistsTogether(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let oldPlans = try [19, 20, 21].map { day in
            ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(day))
        }
        for occurrence in oldPlans { try fixture.scheduled.save(occurrence) }
        var edited = fixture.task
        edited.frequency = .timesPerWeek(1)

        try fixture.service.update(edited, today: fixture.date(19), dailyLimit: 30)

        let saved = try #require(try fixture.tasks.fetchAll().first { $0.id == edited.id })
        #expect(saved.frequency == .timesPerWeek(1))
        let occurrences = try fixture.scheduled.fetchAll(for: edited.id)
        #expect(occurrences.filter { $0.status == .cancelled }.count == 3)
        #expect(occurrences.filter { $0.status == .planned }.count == 1)

        try fixture.service.update(edited, today: fixture.date(19), dailyLimit: 30)
        let repeated = try fixture.scheduled.fetchAll(for: edited.id)
        #expect(Set(repeated.map(\.id)) == Set(occurrences.map(\.id)))
        #expect(repeated.filter { $0.status == .planned }.count == 1)
    }

    @Test(arguments: [false, true])
    func nameEditDoesNotReplanExistingOccurrences(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(19))
        try fixture.scheduled.save(occurrence)
        var edited = fixture.task
        edited.name = "New name"

        try fixture.service.update(edited, today: fixture.date(19), dailyLimit: 120)

        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try fixture.tasks.fetchAll().first(where: { $0.id == edited.id })?.name == "New name")
    }

    @Test(arguments: [false, true])
    func durationEditReplansWhenEffectiveDurationChanges(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let occurrence = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(19))
        try fixture.scheduled.save(occurrence)
        var edited = fixture.task
        edited.estimatedDuration = .thirtyMinutes

        try fixture.service.update(edited, today: fixture.date(19), dailyLimit: 30)

        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .cancelled)
        #expect(try fixture.tasks.fetchAll().first(where: { $0.id == edited.id })?.estimatedDuration == .thirtyMinutes)
    }

    @Test func estimateEditKeepsPlanWhenLearnedDurationIsUnchanged() throws {
        let fixture = try Fixture(useSwiftData: false)
        var learned = fixture.task
        learned.learnedDuration = 12
        try fixture.transaction.apply(task: learned, schedule: ScheduleMutation())
        let occurrence = ScheduledTask(taskId: learned.id, scheduledDate: try fixture.date(19))
        try fixture.scheduled.save(occurrence)
        var edited = learned
        edited.estimatedDuration = .thirtyMinutes

        try fixture.service.update(edited, today: fixture.date(19), dailyLimit: 120)

        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try fixture.tasks.fetchAll().first(where: { $0.id == edited.id })?.learnedDuration == 12)
    }

    @Test(arguments: [false, true])
    func failedScheduleWriteRollsBackTaskEdit(useSwiftData: Bool) throws {
        let fixture = try Fixture(useSwiftData: useSwiftData)
        let original = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(19))
        try fixture.scheduled.save(original)
        var edited = fixture.task
        edited.frequency = .timesPerWeek(1)
        let missing = ScheduledTask(taskId: fixture.task.id, scheduledDate: try fixture.date(20), status: .cancelled)
        var changed = original
        changed.status = .cancelled

        #expect(throws: (any Error).self) {
            try fixture.transaction.apply(
                task: edited, schedule: ScheduleMutation(occurrencesToUpdate: [changed, missing])
            )
        }

        let saved = try #require(try fixture.tasks.fetchAll().first { $0.id == fixture.task.id })
        #expect(saved.frequency == .daily)
        #expect(try fixture.scheduled.fetchSingle(for: original.id)?.status == .planned)
        if let container = fixture.container {
            let context = ModelContext(container)
            let persistedTask = try #require(context.fetch(FetchDescriptor<RoomTaskEntity>()).first)
            let persistedOccurrence = try #require(context.fetch(FetchDescriptor<ScheduledTaskEntity>()).first)
            #expect(FrequencyEncoder().decode(persistedTask.frequencyEncoded) == .daily)
            #expect(persistedOccurrence.statusEncoded == ScheduledTaskStatus.planned.rawValue)
        }
    }

    @Test func swiftDataPendingChangesAreNotRolledBack() throws {
        let container = try makeContainer()
        let repository = SwiftDataTaskPlanTransactionRepository(container: container)
        let pending = RoomEntity(name: "Unsaved", icon: "house")
        container.mainContext.insert(pending)
        let task = RoomTask(name: "Task", roomId: UUID(), frequency: .daily, estimatedDuration: .fiveMinutes)

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try repository.apply(task: task, schedule: ScheduleMutation())
        }
        #expect(container.mainContext.hasChanges)
        #expect(try container.mainContext.fetch(FetchDescriptor<RoomEntity>()).contains { $0.id == pending.id })
    }

    @Test func scheduleReplanDoesNotDiscardUnrelatedPendingChanges() throws {
        let container = try makeContainer()
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let pending = RoomEntity(name: "Unsaved", icon: "house")
        container.mainContext.insert(pending)

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try scheduled.apply(ScheduleMutation())
        }
        #expect(container.mainContext.hasChanges)
        #expect(try container.mainContext.fetch(FetchDescriptor<RoomEntity>()).contains { $0.id == pending.id })
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
                           CompletedTaskEntity.self, SkippedTaskEntity.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private struct Stores {
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let completed: CompletedTaskManager
        let skipped: SkippedTaskManager
        let transaction: any TaskPlanTransactionRepository
        let container: ModelContainer?
    }

    @MainActor
    private struct Fixture {
        let calendar: Calendar
        let task: RoomTask
        let tasks: RoomTaskManager
        let scheduled: ScheduledTaskManager
        let transaction: any TaskPlanTransactionRepository
        let container: ModelContainer?
        let service: TaskScheduleUpdateService

        init(useSwiftData: Bool) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let room = Room(name: "Kitchen", kind: .kitchen)
            let stores = try useSwiftData ? Self.swiftData(room: room) : Self.mock(room: room)
            let created = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 1)))
            let task = RoomTask(name: "Task", roomId: room.id, frequency: .daily,
                                estimatedDuration: .fifteenMinutes, createdAt: created)
            try stores.tasks.save(task)
            self.calendar = calendar
            self.task = task
            tasks = stores.tasks
            scheduled = stores.scheduled
            transaction = stores.transaction
            container = stores.container
            service = TaskScheduleUpdateService(tasks: stores.tasks, scheduled: stores.scheduled,
                                                completed: stores.completed, skipped: stores.skipped,
                                                scheduler: SchedulingService(), transaction: stores.transaction,
                                                calendar: calendar)
        }

        func date(_ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day)))
        }

        private static func mock(room: Room) throws -> Stores {
            let rooms = MockRoomRepository(items: [])
            try RoomManager(repository: rooms).save(room)
            let taskRepository = MockRoomTaskRepository(items: [])
            let scheduled = MockScheduledTaskRepository()
            let skipped = MockSkippedTaskRepository()
            skipped.items = []
            return Stores(
                tasks: RoomTaskManager(taskRepository: taskRepository, roomRepository: rooms),
                scheduled: ScheduledTaskManager(repository: scheduled),
                completed: CompletedTaskManager(repository: MockCompletedTaskRepository(items: [])),
                skipped: SkippedTaskManager(repository: skipped),
                transaction: MockTaskPlanTransactionRepository(tasks: taskRepository, rooms: rooms,
                                                                    scheduled: scheduled), container: nil
            )
        }

        private static func swiftData(room: Room) throws -> Stores {
            let container = try ModelContainer(for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self,
                                               CompletedTaskEntity.self, SkippedTaskEntity.self,
                                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let rooms = SwiftDataRoomRepository(container: container)
            try RoomManager(repository: rooms).save(room)
            return Stores(
                tasks: RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                       roomRepository: rooms),
                scheduled: ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container)),
                completed: CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container)),
                skipped: SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container)),
                transaction: SwiftDataTaskPlanTransactionRepository(container: container), container: container
            )
        }
    }
}
