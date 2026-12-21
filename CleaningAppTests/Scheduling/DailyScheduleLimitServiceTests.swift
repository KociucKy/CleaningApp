import Foundation
import Testing
import UserDefaultsKit
@testable import CleaningApp

// MARK: - DailyScheduleLimitServiceTests

@Suite(.tags(.home, .critical))
@MainActor
struct DailyScheduleLimitServiceTests {
    @Test(arguments: [(-20, 5), (500, 120)])
    func updateClampsAndCommitsThePlanAndLimit(requested: Int, expected: Int) throws {
        let fixture = Fixture()

        try fixture.service.update(requested, today: fixture.today)

        #expect(fixture.scheduled.applyCount == 1)
        #expect(fixture.scheduled.limitDuringApply == 30)
        #expect(try fixture.service.currentLimit() == expected)
    }

    @Test func legacyValueIsUsedUntilTheFirstAtomicUpdate() throws {
        let fixture = Fixture()
        fixture.store.set(45, for: .dailyScheduleLimit)
        #expect(try fixture.service.currentLimit() == 45)

        try fixture.service.update(20, today: fixture.today)
        fixture.store.set(60, for: .dailyScheduleLimit)
        let reopened = DailyScheduleLimitService(
            coordinator: fixture.coordinator,
            transaction: LimitPlanTransactionManager(repository: fixture.transactionRepository),
            store: fixture.store
        )
        #expect(try reopened.currentLimit() == 20)
        try reopened.update(20, today: fixture.today)
        #expect(fixture.scheduled.applyCount == 1)
    }

    @Test func failedLimitReadDoesNotFallBackOrModifyThePlan() throws {
        let fixture = Fixture()
        fixture.store.set(45, for: .dailyScheduleLimit)
        let service = DailyScheduleLimitService(
            coordinator: fixture.coordinator,
            transaction: LimitPlanTransactionManager(repository: FailingLimitRepository()),
            store: fixture.store
        )

        #expect(throws: TestError.failed) { try service.currentLimit() }
        #expect(throws: TestError.failed) { try service.update(20, today: fixture.today) }
        #expect(fixture.scheduled.applyCount == 0)
        #expect(fixture.store.get(.dailyScheduleLimit) == 45)
    }

    @Test func unchangedLimitDoesNotReplanIncludingAfterClamping() throws {
        let fixture = Fixture()
        try fixture.service.update(30, today: fixture.today)
        fixture.store.set(5, for: .dailyScheduleLimit)
        try fixture.service.update(-1, today: fixture.today)

        #expect(fixture.scheduled.applyCount == 0)
        #expect(try fixture.service.currentLimit() == 5)
    }

    @Test func failedReplanPreservesTheSettingAndExistingSchedule() throws {
        let fixture = Fixture()
        let occurrence = ScheduledTask(taskId: UUID(), scheduledDate: fixture.today)
        try fixture.scheduled.save(ScheduledTaskMapper().toEntity(occurrence))
        fixture.scheduled.shouldFail = true

        #expect(throws: TestError.failed) {
            try fixture.service.update(20, today: fixture.today)
        }

        #expect(fixture.scheduled.applyCount == 1)
        #expect(try fixture.service.currentLimit() == 30)
        #expect(try fixture.scheduled.fetchSingle(for: occurrence.id)?.statusEncoded
            == ScheduledTaskStatus.planned.rawValue)
    }

    @Test func successfulUpdateReplansAutomaticWorkAndPreservesManuallyMovedTasks() throws {
        let fixture = Fixture()
        let room = Room(name: "Kitchen", kind: .kitchen)
        try fixture.rooms.save(room)
        let automatic = RoomTask(name: "Automatic", roomId: room.id, frequency: .timesPerWeek(1),
                                 estimatedDuration: .fifteenMinutes, createdAt: fixture.today)
        let manual = RoomTask(name: "Manual", roomId: room.id, frequency: .timesPerWeek(1),
                              estimatedDuration: .fifteenMinutes, createdAt: fixture.today)
        try fixture.tasks.save(automatic)
        try fixture.tasks.save(manual)
        let original = ScheduledTask(taskId: automatic.id, scheduledDate: fixture.today)
        let source = ScheduledTask(taskId: manual.id, scheduledDate: fixture.today, status: .postponed)
        let moved = ScheduledTask(taskId: manual.id, scheduledDate: fixture.today, sourceOccurrenceId: source.id)
        for occurrence in [original, source, moved] { try fixture.occurrences.save(occurrence) }

        try fixture.service.update(10, today: fixture.today)

        #expect(try fixture.service.currentLimit() == 10)
        #expect(try fixture.occurrences.fetchSingle(for: original.id)?.status == .cancelled)
        #expect(try fixture.occurrences.fetchSingle(for: moved.id) == moved)
        let replacement = try #require(fixture.occurrences.fetchAll().first {
            $0.taskId == automatic.id && $0.status == .planned
        })
        #expect(!Calendar.current.isDate(replacement.scheduledDate, inSameDayAs: moved.scheduledDate))
    }

    private enum TestError: Error { case failed }

    @MainActor
    private struct FailingLimitRepository: LimitPlanTransactionRepository {
        func fetchSettings() throws -> ScheduleSettings? { throw TestError.failed }
        func apply(settings: ScheduleSettings, schedule: ScheduleMutation) throws { throw TestError.failed }
    }

    @MainActor
    private final class Fixture {
        let today = Date(timeIntervalSince1970: 1_792_411_200)
        let store: MockUserDefaultsStore
        let rooms: RoomManager
        let tasks: RoomTaskManager
        let scheduled: TrackingScheduledRepository
        let occurrences: ScheduledTaskManager
        let coordinator: CleaningScheduleCoordinator
        let transactionRepository: MockLimitPlanTransactionRepository
        let service: DailyScheduleLimitService

        init() {
            let store = MockUserDefaultsStore()
            let roomRepository = MockRoomRepository(items: [])
            let taskRepository = MockRoomTaskRepository(items: [])
            let scheduledRepository = MockScheduledTaskRepository()
            let completedRepository = MockCompletedTaskRepository(items: [])
            let skippedRepository = MockSkippedTaskRepository()
            skippedRepository.items = []
            let rooms = RoomManager(repository: roomRepository)
            let tasks = RoomTaskManager(taskRepository: taskRepository, roomRepository: roomRepository)
            let scheduled = TrackingScheduledRepository(repository: scheduledRepository, store: store)
            let occurrences = ScheduledTaskManager(repository: scheduled)
            let coordinator = CleaningScheduleCoordinator(
                roomTaskManager: tasks, scheduledTaskManager: occurrences,
                completedTaskManager: CompletedTaskManager(repository: completedRepository),
                skippedTaskManager: SkippedTaskManager(repository: skippedRepository),
                completionTransaction: CompletionTransactionManager(repository: MockCompletionTransactionRepository(
                    scheduledRepository: scheduledRepository, completedRepository: completedRepository
                )),
                skipTransaction: SkipTransactionManager(repository: MockSkipTransactionRepository(
                    scheduledRepository: scheduledRepository, skippedRepository: skippedRepository
                ))
            )
            self.rooms = rooms
            self.store = store
            self.tasks = tasks
            self.scheduled = scheduled
            self.occurrences = occurrences
            self.coordinator = coordinator
            let transactionRepository = MockLimitPlanTransactionRepository(scheduled: scheduled)
            self.transactionRepository = transactionRepository
            service = DailyScheduleLimitService(
                coordinator: coordinator,
                transaction: LimitPlanTransactionManager(repository: transactionRepository),
                store: store
            )
        }
    }

    @MainActor
    private final class TrackingScheduledRepository: ScheduledTaskRepository {
        let repository: MockScheduledTaskRepository
        let store: MockUserDefaultsStore
        private(set) var applyCount = 0
        private(set) var limitDuringApply: Int?
        var shouldFail = false

        init(repository: MockScheduledTaskRepository, store: MockUserDefaultsStore) {
            self.repository = repository
            self.store = store
        }

        func fetchAll() throws -> [ScheduledTaskEntity] { try repository.fetchAll() }
        func fetchPlanned(before endDate: Date) throws -> [ScheduledTaskEntity] {
            try repository.fetchPlanned(before: endDate)
        }
        func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTaskEntity] {
            try repository.fetchAll(from: startDate, through: endDate)
        }
        func fetchAll(for taskId: UUID) throws -> [ScheduledTaskEntity] { try repository.fetchAll(for: taskId) }
        func fetchSingle(for id: UUID) throws -> ScheduledTaskEntity? { try repository.fetchSingle(for: id) }
        func save(_ item: ScheduledTaskEntity) throws { try repository.save(item) }
        func update(_ item: ScheduledTaskEntity) throws { try repository.update(item) }
        func delete(_ item: ScheduledTaskEntity) throws { try repository.delete(item) }
        func apply(updates: [ScheduledTaskEntity], insertions: [ScheduledTaskEntity]) throws {
            applyCount += 1
            limitDuringApply = store.get(.dailyScheduleLimit)
            if shouldFail { throw TestError.failed }
            try repository.apply(updates: updates, insertions: insertions)
        }
    }
}
