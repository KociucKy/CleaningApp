import Foundation
import SwiftData
import Testing
import UserDefaultsKit
@testable import CleaningApp

// MARK: - DailyScheduleLimitTransactionTests

@Suite(.tags(.home, .critical))
@MainActor
struct DailyScheduleLimitTransactionTests {
    @Test(arguments: [5, 30, 120])
    func settingsMapperPreservesDailyLimitInBothDirections(limit: Int) {
        let mapper = ScheduleSettingsMapper()
        let settings = ScheduleSettings(dailyLimit: limit)

        let entity = mapper.toEntity(settings)

        #expect(entity.dailyLimit == limit)
        #expect(mapper.toDomain(entity) == settings)
    }
    @Test func serviceUpdatesTheSwiftDataLimitAndPlanInOneTransaction() throws {
        let container = try ModelContainer(
            for: RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self, SkippedTaskEntity.self,
            CompletedTaskEntity.self, ScheduleSettingsEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let roomRepository = SwiftDataRoomRepository(container: container)
        let rooms = RoomManager(repository: roomRepository)
        let tasks = RoomTaskManager(taskRepository: SwiftDataRoomTaskRepository(container: container),
                                    roomRepository: roomRepository)
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let completed = CompletedTaskManager(repository: SwiftDataCompletedTaskRepository(container: container))
        let skipped = SkippedTaskManager(repository: SwiftDataSkippedTaskRepository(container: container))
        let completionTransaction = CompletionTransactionManager(
            repository: SwiftDataCompletionTransactionRepository(container: container)
        )
        let completionCoordinator = CompletionReconciliationCoordinator(
            roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completed,
            skippedTaskManager: skipped, completionTransaction: completionTransaction
        )
        let coordinator = CleaningScheduleCoordinator(
            roomTaskManager: tasks, scheduledTaskManager: scheduled, completedTaskManager: completed,
            skippedTaskManager: skipped, completionCoordinator: completionCoordinator,
            skipTransaction: SkipTransactionManager(
                repository: SwiftDataSkipTransactionRepository(container: container)
            )
        )
        let transaction = LimitPlanTransactionManager(
            repository: SwiftDataLimitPlanTransactionRepository(container: container)
        )
        let legacyStore = MockUserDefaultsStore()
        legacyStore.set(45, for: .dailyScheduleLimit)
        let service = DailyScheduleLimitService(coordinator: coordinator, transaction: transaction, store: legacyStore)
        let today = Date(timeIntervalSince1970: 1_792_411_200)
        let room = Room(name: "Kitchen", kind: .kitchen)
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .timesPerWeek(1),
                            estimatedDuration: .fifteenMinutes, createdAt: today)
        try rooms.save(room)
        try tasks.save(task)
        let original = ScheduledTask(taskId: task.id, scheduledDate: today)
        try scheduled.save(original)

        #expect(try service.currentLimit() == 45)
        try service.update(20, today: today)

        #expect(try service.currentLimit() == 20)
        #expect(legacyStore.get(.dailyScheduleLimit) == 45)
        #expect(try scheduled.fetchSingle(for: original.id)?.status == .cancelled)
        #expect(try scheduled.fetchAll().contains { $0.taskId == task.id && $0.status == .planned })
    }

    @Test func swiftDataCommitsLimitAndScheduleTogether() throws {
        let container = try makeContainer()
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let transaction = SwiftDataLimitPlanTransactionRepository(container: container)
        var occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try scheduled.save(occurrence)
        occurrence.status = .cancelled
        let replacement = ScheduledTask(taskId: occurrence.taskId, scheduledDate: Date())

        try transaction.apply(settings: ScheduleSettings(dailyLimit: 20), schedule: ScheduleMutation(
            occurrencesToCreate: [replacement], occurrencesToUpdate: [occurrence]
        ))

        #expect(try transaction.fetchSettings()?.dailyLimit == 20)
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .cancelled)
        #expect(try scheduled.fetchSingle(for: replacement.id)?.status == .planned)
    }

    @Test func freshStartPersistsTheCutoffAndClearsCarryoverWithoutChangingHistory() throws {
        let preview = DevPreview(roomRepository: MockRoomRepository(items: []),
                                 taskRepository: MockRoomTaskRepository(items: []))
        let room = Room(name: "Kitchen", kind: .kitchen)
        let calendar = Calendar.current
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)))
        let previousMonth = try #require(calendar.date(byAdding: .month, value: -1, to: today))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        let task = RoomTask(name: "Counters", roomId: room.id, frequency: .timesPerMonth(8),
                            estimatedDuration: .fifteenMinutes, createdAt: previousMonth)
        try preview.roomManager.save(room)
        try preview.roomTaskManager.save(task)
        let postponed = ScheduledTask(taskId: task.id, scheduledDate: yesterday, status: .postponed)
        let carried = ScheduledTask(taskId: task.id, scheduledDate: today, originalScheduledDate: yesterday,
                                    sourceOccurrenceId: postponed.id)
        let skipped = ScheduledTask(taskId: task.id, scheduledDate: yesterday, status: .skipped)
        let completed = ScheduledTask(taskId: task.id, scheduledDate: yesterday, status: .completed,
                                      sourceOccurrenceId: skipped.id)
        let completion = CompletedTask(taskId: task.id, scheduledTaskId: completed.id, completedAt: yesterday)
        for occurrence in [postponed, carried, skipped, completed] {
            try preview.scheduledTaskManager.save(occurrence)
        }
        try preview.completedTaskManager.save(completion)
        try preview.skippedTaskManager.save(SkippedTask(taskId: task.id, scheduledTaskId: skipped.id,
                                                        originalDate: yesterday, skippedAt: yesterday))
        let store = MockUserDefaultsStore()
        store.set(45, for: .dailyScheduleLimit)
        let service = DailyScheduleLimitService(coordinator: preview.cleaningScheduleCoordinator,
                                                transaction: preview.dailyLimitTransaction, store: store)

        try service.startFresh(today: today)

        let settings = try preview.dailyLimitTransaction.fetchSettings()
        #expect(settings == ScheduleSettings(dailyLimit: 45, freshStartDate: today))
        #expect(try preview.scheduledTaskManager.fetchSingle(for: postponed.id)?.status == .cancelled)
        #expect(try preview.scheduledTaskManager.fetchSingle(for: carried.id)?.status == .cancelled)
        #expect(try preview.scheduledTaskManager.fetchSingle(for: skipped.id) == skipped)
        #expect(try preview.scheduledTaskManager.fetchSingle(for: completed.id) == completed)
        #expect(try preview.completedTaskManager.fetchAll(for: task.id).map(\.id) == [completion.id])
        #expect(try preview.skippedTaskManager.fetchAll(for: task.id).count == 1)

        let firstPlan = try preview.scheduledTaskManager.fetchAll()
        #expect(firstPlan.contains { $0.taskId == task.id && $0.status == .planned })
        try preview.cleaningScheduleCoordinator.refresh(today: today, dailyLimit: 45)
        #expect(try Set(preview.scheduledTaskManager.fetchAll()) == Set(firstPlan))
        try service.update(30, today: today)
        #expect(try preview.dailyLimitTransaction.fetchSettings()?.freshStartDate == today)
        #expect(try preview.scheduledTaskManager.fetchAll().allSatisfy {
            $0.status != .postponed && ($0.status != .planned || $0.originalScheduledDate >= today)
        })
    }

    @Test(arguments: [false, true])
    func failedScheduleWriteLeavesThePreviousLimitAndPlan(hasStoredLimit: Bool) throws {
        let container = try makeContainer()
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let transaction = SwiftDataLimitPlanTransactionRepository(container: container)
        var occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try scheduled.save(occurrence)
        if hasStoredLimit {
            try transaction.apply(settings: ScheduleSettings(dailyLimit: 30), schedule: ScheduleMutation())
        }
        occurrence.status = .cancelled

        #expect(throws: CleaningScheduleCoordinatorError.duplicateScheduledTask) {
            try transaction.apply(settings: ScheduleSettings(dailyLimit: 20, freshStartDate: occurrence.updatedAt),
                                  schedule: ScheduleMutation(
                occurrencesToCreate: [occurrence], occurrencesToUpdate: [occurrence]
            ))
        }

        #expect(try transaction.fetchSettings()?.dailyLimit == (hasStoredLimit ? 30 : nil))
        #expect(try transaction.fetchSettings()?.freshStartDate == nil)
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
    }

    @Test func settingsFailureRollsBackScheduleUpdates() throws {
        let container = try makeContainer()
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let transaction = SwiftDataLimitPlanTransactionRepository(container: container)
        var occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try scheduled.save(occurrence)
        container.mainContext.insert(ScheduleSettingsEntity(dailyLimit: 30))
        container.mainContext.insert(ScheduleSettingsEntity(dailyLimit: 40))
        try container.mainContext.save()
        occurrence.status = .cancelled

        #expect(throws: CleaningScheduleCoordinatorError.inconsistentScheduleSettings) {
            try transaction.apply(settings: ScheduleSettings(dailyLimit: 20),
                                  schedule: ScheduleMutation(occurrencesToUpdate: [occurrence]))
        }

        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .planned)
        #expect(try container.mainContext.fetch(FetchDescriptor<ScheduleSettingsEntity>()).count == 2)
    }

    @Test func pendingContextChangesAreNotCommittedOrRolledBack() throws {
        let container = try makeContainer()
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        let occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try scheduled.save(occurrence)
        let id = occurrence.id
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { $0.id == id })
        let entity = try #require(container.mainContext.fetch(descriptor).first)
        entity.statusEncoded = ScheduledTaskStatus.skipped.rawValue
        let transaction = SwiftDataLimitPlanTransactionRepository(container: container)

        #expect(throws: CleaningScheduleCoordinatorError.pendingPersistenceChanges) {
            try transaction.apply(settings: ScheduleSettings(dailyLimit: 20), schedule: ScheduleMutation())
        }
        #expect(container.mainContext.hasChanges)
        #expect(entity.statusEncoded == ScheduledTaskStatus.skipped.rawValue)
        #expect(try transaction.fetchSettings()?.dailyLimit == nil)
        container.mainContext.rollback()
    }

    @Test func existingStoreMigratesAndAtomicChangesSurviveReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("schedule.store")
        let occurrence = ScheduledTask(taskId: UUID(), scheduledDate: Date())
        try writeLegacyStore(at: url, occurrence: occurrence)
        try updateMigratedStore(at: url, occurrence: occurrence)

        let container = try persistentContainer(at: url, includeSettings: true)
        let transaction = SwiftDataLimitPlanTransactionRepository(container: container)
        let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
        #expect(try transaction.fetchSettings()?.dailyLimit == 20)
        #expect(try transaction.fetchSettings()?.freshStartDate == occurrence.updatedAt)
        #expect(try scheduled.fetchSingle(for: occurrence.id)?.status == .cancelled)
        let rooms = try container.mainContext.fetch(FetchDescriptor<RoomEntity>())
        let tasks = try container.mainContext.fetch(FetchDescriptor<RoomTaskEntity>())
        #expect(rooms.count == 1)
        #expect(tasks.first?.id == occurrence.taskId)
        #expect(tasks.first?.room?.id == rooms.first?.id)
        #expect(try container.mainContext.fetch(FetchDescriptor<CompletedTaskEntity>()).count == 1)
        #expect(try container.mainContext.fetch(FetchDescriptor<SkippedTaskEntity>()).count == 1)
    }

    private func writeLegacyStore(at url: URL, occurrence: ScheduledTask) throws {
        try autoreleasepool {
            let container = try persistentContainer(at: url, includeSettings: false)
            let room = RoomEntity(name: "Kitchen", icon: "fork.knife")
            let task = RoomTaskEntity(id: occurrence.taskId, name: "Counters", room: room,
                                      frequencyEncoded: FrequencyEncoder().encode(.daily), estimatedDuration: 15)
            container.mainContext.insert(room)
            container.mainContext.insert(task)
            container.mainContext.insert(ScheduledTaskMapper().toEntity(occurrence))
            container.mainContext.insert(CompletedTaskEntity(taskId: task.id, roomId: room.id))
            container.mainContext.insert(SkippedTaskEntity(taskId: task.id, originalDate: occurrence.scheduledDate))
            try container.mainContext.save()
        }
    }

    private func updateMigratedStore(at url: URL, occurrence: ScheduledTask) throws {
        try autoreleasepool {
            let container = try persistentContainer(at: url, includeSettings: true)
            let transaction = SwiftDataLimitPlanTransactionRepository(container: container)
            let scheduled = ScheduledTaskManager(repository: SwiftDataScheduledTaskRepository(container: container))
            #expect(try transaction.fetchSettings()?.dailyLimit == nil)
            var stored = try #require(try scheduled.fetchSingle(for: occurrence.id))
            stored.status = .cancelled
            try transaction.apply(settings: ScheduleSettings(dailyLimit: 20, freshStartDate: occurrence.updatedAt),
                                  schedule: ScheduleMutation(occurrencesToUpdate: [stored]))
        }
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: ScheduledTaskEntity.self, ScheduleSettingsEntity.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func persistentContainer(at url: URL, includeSettings: Bool) throws -> ModelContainer {
        var types: [any PersistentModel.Type] = [
            RoomEntity.self, RoomTaskEntity.self, ScheduledTaskEntity.self, SkippedTaskEntity.self,
            CompletedTaskEntity.self
        ]
        if includeSettings { types.insert(ScheduleSettingsEntity.self, at: 3) }
        let schema = Schema(types)
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
