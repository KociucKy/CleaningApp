import Foundation
import SwiftData
import LogKit

// MARK: - BuildConfiguration

enum BuildConfiguration {
	case mock, dev, prod
}

// MARK: - Dependencies

@MainActor
struct Dependencies {
	// MARK: - Properties

	let dependencyContainer: DependencyContainer

	// MARK: - Init

	init(config: BuildConfiguration) {
		let onboardingFlowState = OnboardingFlowState()
		let completionTrendService = CompletionTrendService()
		let logManager = LogManager(services: [
			ConsoleService(subsystem: "com.jakubkociucki.cleaningapp", category: "Scheduling")
		])
		let recurrenceCalculator = SchedulingRecurrenceCalculator()
		let monthlyPlanner = SchedulingMonthlyQuotaPlanner()
		let scheduleChanges = ScheduleChangeTracker()
		let activityHistory = GamificationHistoryStore()
		// swiftlint:disable:next force_try
		let modelContainer = try! ModelContainer(
			for: RoomEntity.self,
			RoomTaskEntity.self,
			ScheduledTaskEntity.self,
			ScheduleSettingsEntity.self,
			SkippedTaskEntity.self,
			CompletedTaskEntity.self
		)
		let services = Self.makePersistenceServices(
			config: config,
			modelContainer: modelContainer,
			scheduleChanges: scheduleChanges, activityHistory: activityHistory
		)
		let schedulingService = SchedulingService(
			recurrenceCalculator: recurrenceCalculator,
			monthlyRecoveryPlanner: SchedulingMonthlyRecoveryPlanner(monthlyPlanner: monthlyPlanner),
			logManager: logManager,
			loadFreshStartDate: { try services.dailyLimitTransaction.fetchSettings()?.freshStartDate }
		)

		let completionReconciliationCoordinator = CompletionReconciliationCoordinator(
			roomTaskManager: services.roomTaskManager,
			scheduledTaskManager: services.scheduledTaskManager,
			completedTaskManager: services.completedTaskManager,
			skippedTaskManager: services.skippedTaskManager,
			completionTransaction: services.completionTransaction,
			schedulingService: schedulingService, recurrenceCalculator: recurrenceCalculator
		)
		let cleaningScheduleCoordinator = CleaningScheduleCoordinator(
			roomTaskManager: services.roomTaskManager,
			scheduledTaskManager: services.scheduledTaskManager,
			completedTaskManager: services.completedTaskManager,
			skippedTaskManager: services.skippedTaskManager,
			completionCoordinator: completionReconciliationCoordinator,
			skipTransaction: services.skipTransaction,
			schedulingService: schedulingService, recurrenceCalculator: recurrenceCalculator
		)

		let dependencyContainer = DependencyContainer()
		services.register(in: dependencyContainer)
		dependencyContainer.register(LogManager.self, service: logManager)
		dependencyContainer.register(ScheduleChangeTracker.self, service: scheduleChanges)
		dependencyContainer.register(GamificationHistoryStore.self, service: activityHistory)
		dependencyContainer.register(SchedulingService.self, service: schedulingService)
		dependencyContainer.register(CleaningScheduleCoordinator.self, service: cleaningScheduleCoordinator)
		dependencyContainer.register(DailyScheduleLimitService.self, service: DailyScheduleLimitService(
			coordinator: cleaningScheduleCoordinator, transaction: services.dailyLimitTransaction
		))
		dependencyContainer.register(ScheduleReadService.self, service: ScheduleReadService(
			rooms: services.roomManager, tasks: services.roomTaskManager, scheduled: services.scheduledTaskManager,
			completions: services.completedTaskManager
		))
		dependencyContainer.register(RoomStructureScheduleCoordinator.self, service: RoomStructureScheduleCoordinator(
			rooms: services.roomManager, tasks: services.roomTaskManager, scheduled: services.scheduledTaskManager,
			completed: services.completedTaskManager, skipped: services.skippedTaskManager,
			scheduler: schedulingService, transaction: services.roomStructureTransaction,
			recurrenceCalculator: recurrenceCalculator
		))
		dependencyContainer.register(TaskScheduleUpdateCoordinator.self, service: TaskScheduleUpdateCoordinator(
			tasks: services.roomTaskManager, scheduled: services.scheduledTaskManager,
			completed: services.completedTaskManager, skipped: services.skippedTaskManager,
			scheduler: schedulingService, transaction: services.taskScheduleTransaction,
			recurrenceCalculator: recurrenceCalculator
		))
		dependencyContainer.register(CompletionHistoryReadService.self, service: CompletionHistoryReadService(
			roomTaskManager: services.roomTaskManager,
			completedTaskManager: services.completedTaskManager
		))
		dependencyContainer.register(CompletionReconciliationCoordinator.self, service: completionReconciliationCoordinator)
		dependencyContainer.register(CompletionTrendServicing.self, service: completionTrendService)
		dependencyContainer.register(OnboardingFlowState.self, service: onboardingFlowState)
		self.dependencyContainer = dependencyContainer
	}

	// MARK: - Private

	private static func makePersistenceServices(
		config: BuildConfiguration,
		modelContainer: ModelContainer,
		scheduleChanges: ScheduleChangeTracker,
		activityHistory: GamificationHistoryStore
	) -> PersistenceServices {
		switch config {
		case .mock:
			let roomRepository = MockRoomRepository()
			let taskRepository = MockRoomTaskRepository()
			let scheduledRepository = MockScheduledTaskRepository()
			let completedRepository = MockCompletedTaskRepository()
			let skippedRepository = MockSkippedTaskRepository()
			return PersistenceServices(
				roomManager: RoomManager(repository: roomRepository),
				roomTaskManager: RoomTaskManager(
					taskRepository: taskRepository,
					roomRepository: roomRepository
				),
				scheduledTaskManager: ScheduledTaskManager(
					repository: scheduledRepository, changes: scheduleChanges
				),
				completedTaskManager: CompletedTaskManager(
					repository: completedRepository, activityHistory: activityHistory
				),
				skippedTaskManager: SkippedTaskManager(
					repository: skippedRepository, changes: scheduleChanges
				),
				completionTransaction: CompletionTransactionManager(
					repository: MockCompletionTransactionRepository(
						scheduledRepository: scheduledRepository, completedRepository: completedRepository
					), changes: scheduleChanges, activityHistory: activityHistory
				),
				skipTransaction: SkipTransactionManager(
					repository: MockSkipTransactionRepository(
						scheduledRepository: scheduledRepository, skippedRepository: skippedRepository
					), changes: scheduleChanges
				),
				taskScheduleTransaction: TaskPlanTransactionManager(
					repository: MockTaskPlanTransactionRepository(
						tasks: taskRepository, rooms: roomRepository, scheduled: scheduledRepository
					), changes: scheduleChanges
				),
				roomStructureTransaction: RoomPlanTransactionManager(
					repository: MockRoomPlanTransactionRepository(
						rooms: roomRepository, tasks: taskRepository, scheduled: scheduledRepository
					), changes: scheduleChanges
				),
				dailyLimitTransaction: LimitPlanTransactionManager(
					repository: MockLimitPlanTransactionRepository(scheduled: scheduledRepository), changes: scheduleChanges
				),
				notificationScheduler: mockNotificationScheduler,
				onboardingState: OnboardingState()
			)
		case .dev, .prod:
			let roomRepository = SwiftDataRoomRepository(container: modelContainer)
			return PersistenceServices(
				roomManager: RoomManager(repository: roomRepository),
				roomTaskManager: RoomTaskManager(
					taskRepository: SwiftDataRoomTaskRepository(container: modelContainer),
					roomRepository: roomRepository
				),
				scheduledTaskManager: ScheduledTaskManager(
					repository: SwiftDataScheduledTaskRepository(container: modelContainer), changes: scheduleChanges
				),
				completedTaskManager: CompletedTaskManager(
					repository: SwiftDataCompletedTaskRepository(container: modelContainer), activityHistory: activityHistory
				),
				skippedTaskManager: SkippedTaskManager(
					repository: SwiftDataSkippedTaskRepository(container: modelContainer), changes: scheduleChanges
				),
				completionTransaction: CompletionTransactionManager(
					repository: SwiftDataCompletionTransactionRepository(container: modelContainer), changes: scheduleChanges,
					activityHistory: activityHistory
				),
				skipTransaction: SkipTransactionManager(
					repository: SwiftDataSkipTransactionRepository(container: modelContainer), changes: scheduleChanges
				),
				taskScheduleTransaction: TaskPlanTransactionManager(
					repository: SwiftDataTaskPlanTransactionRepository(container: modelContainer), changes: scheduleChanges
				),
				roomStructureTransaction: RoomPlanTransactionManager(
					repository: SwiftDataRoomPlanTransactionRepository(container: modelContainer), changes: scheduleChanges
				),
				dailyLimitTransaction: LimitPlanTransactionManager(
					repository: SwiftDataLimitPlanTransactionRepository(container: modelContainer), changes: scheduleChanges
				),
				notificationScheduler: NotificationScheduler(),
				onboardingState: OnboardingState()
			)
		}
	}

	private static var mockNotificationScheduler: any NotificationScheduling {
		#if MOCK
			MockNotificationScheduler()
		#else
			NotificationScheduler()
		#endif
	}

	@MainActor
	private struct PersistenceServices {
		let roomManager: RoomManager
		let roomTaskManager: RoomTaskManager
		let scheduledTaskManager: ScheduledTaskManager
		let completedTaskManager: CompletedTaskManager
		let skippedTaskManager: SkippedTaskManager
		let completionTransaction: CompletionTransactionManager
		let skipTransaction: SkipTransactionManager
		let taskScheduleTransaction: TaskPlanTransactionManager
		let roomStructureTransaction: RoomPlanTransactionManager
		let dailyLimitTransaction: LimitPlanTransactionManager
		let notificationScheduler: any NotificationScheduling
		let onboardingState: OnboardingState

		func register(in container: DependencyContainer) {
			container.register(RoomManager.self, service: roomManager)
			container.register(RoomTaskManager.self, service: roomTaskManager)
			container.register(ScheduledTaskManager.self, service: scheduledTaskManager)
			container.register(CompletedTaskManager.self, service: completedTaskManager)
			container.register(SkippedTaskManager.self, service: skippedTaskManager)
			container.register(NotificationScheduling.self, service: notificationScheduler)
			container.register(OnboardingState.self, service: onboardingState)
		}
	}
}

// MARK: - DevPreview

@MainActor
final class DevPreview {
	// MARK: - Shared

	static let shared = DevPreview()

	// MARK: - Properties

	let roomManager: RoomManager
	let roomTaskManager: RoomTaskManager
	let scheduledTaskManager: ScheduledTaskManager
	let completedTaskManager: CompletedTaskManager
	let skippedTaskManager: SkippedTaskManager
	let notificationScheduler: any NotificationScheduling
	let completionTrendService: CompletionTrendService
	let logManager: LogManager
	let recurrenceCalculator: SchedulingRecurrenceCalculator
	let schedulingService: SchedulingService
	let cleaningScheduleCoordinator: CleaningScheduleCoordinator
	let completionReconciliationCoordinator: CompletionReconciliationCoordinator
	let completionTransaction: CompletionTransactionManager
	let taskScheduleTransaction: TaskPlanTransactionManager
	let roomStructureTransaction: RoomPlanTransactionManager
	let dailyLimitTransaction: LimitPlanTransactionManager
	let onboardingState: OnboardingState
	let onboardingFlowState: OnboardingFlowState
	let scheduleChanges: ScheduleChangeTracker
	let activityHistory: GamificationHistoryStore

	var container: DependencyContainer {
		let container = DependencyContainer()
		container.register(RoomManager.self, service: roomManager)
		container.register(ScheduleChangeTracker.self, service: scheduleChanges)
		container.register(GamificationHistoryStore.self, service: activityHistory)
		container.register(LogManager.self, service: logManager)
		container.register(RoomTaskManager.self, service: roomTaskManager)
		container.register(ScheduledTaskManager.self, service: scheduledTaskManager)
		container.register(CompletedTaskManager.self, service: completedTaskManager)
		container.register(SkippedTaskManager.self, service: skippedTaskManager)
		container.register(SchedulingService.self, service: schedulingService)
		container.register(CleaningScheduleCoordinator.self, service: cleaningScheduleCoordinator)
		container.register(DailyScheduleLimitService.self, service: DailyScheduleLimitService(
			coordinator: cleaningScheduleCoordinator, transaction: dailyLimitTransaction
		))
		container.register(ScheduleReadService.self, service: ScheduleReadService(
			rooms: roomManager, tasks: roomTaskManager, scheduled: scheduledTaskManager,
			completions: completedTaskManager
		))
		container.register(RoomStructureScheduleCoordinator.self, service: RoomStructureScheduleCoordinator(
			rooms: roomManager, tasks: roomTaskManager, scheduled: scheduledTaskManager,
			completed: completedTaskManager, skipped: skippedTaskManager,
			scheduler: schedulingService, transaction: roomStructureTransaction,
			recurrenceCalculator: recurrenceCalculator
		))
		container.register(TaskScheduleUpdateCoordinator.self, service: TaskScheduleUpdateCoordinator(
			tasks: roomTaskManager, scheduled: scheduledTaskManager, completed: completedTaskManager,
			skipped: skippedTaskManager, scheduler: schedulingService, transaction: taskScheduleTransaction,
			recurrenceCalculator: recurrenceCalculator
		))
		container.register(CompletionHistoryReadService.self, service: CompletionHistoryReadService(
			roomTaskManager: roomTaskManager,
			completedTaskManager: completedTaskManager
		))
		container.register(CompletionReconciliationCoordinator.self, service: completionReconciliationCoordinator)
		container.register(NotificationScheduling.self, service: notificationScheduler)
		container.register(CompletionTrendServicing.self, service: completionTrendService)
		container.register(CompletionTrendServicing.self, service: completionTrendService)
		container.register(OnboardingState.self, service: onboardingState)
		container.register(OnboardingFlowState.self, service: onboardingFlowState)
		return container
	}

	// MARK: - Init

	init(
		roomRepository: MockRoomRepository? = nil,
		taskRepository: MockRoomTaskRepository? = nil,
		completedRepository: MockCompletedTaskRepository? = nil
	) {
		let roomRepository = roomRepository ?? MockRoomRepository()
		let taskRepository = taskRepository ?? MockRoomTaskRepository()
		let scheduleChanges = ScheduleChangeTracker()
		self.scheduleChanges = scheduleChanges
		let activityHistory = GamificationHistoryStore()
		self.activityHistory = activityHistory
		roomManager = RoomManager(
			repository: roomRepository
		)
		roomTaskManager = RoomTaskManager(
			taskRepository: taskRepository,
			roomRepository: roomRepository
		)
		let scheduledRepository = MockScheduledTaskRepository()
		let dailyLimitTransaction = LimitPlanTransactionManager(
			repository: MockLimitPlanTransactionRepository(scheduled: scheduledRepository), changes: scheduleChanges
		)
		self.dailyLimitTransaction = dailyLimitTransaction
		let completedRepository = completedRepository ?? MockCompletedTaskRepository()
		let skippedRepository = MockSkippedTaskRepository()
		taskScheduleTransaction = TaskPlanTransactionManager(repository: MockTaskPlanTransactionRepository(
			tasks: taskRepository, rooms: roomRepository, scheduled: scheduledRepository
		), changes: scheduleChanges)
		roomStructureTransaction = RoomPlanTransactionManager(repository: MockRoomPlanTransactionRepository(
			rooms: roomRepository, tasks: taskRepository, scheduled: scheduledRepository
		), changes: scheduleChanges)
		scheduledTaskManager = ScheduledTaskManager(repository: scheduledRepository, changes: scheduleChanges)
		completedTaskManager = CompletedTaskManager(repository: completedRepository, activityHistory: activityHistory)
		completionTransaction = CompletionTransactionManager(repository: MockCompletionTransactionRepository(
			scheduledRepository: scheduledRepository,
			completedRepository: completedRepository
		), changes: scheduleChanges, activityHistory: activityHistory)
		skippedTaskManager = SkippedTaskManager(
			repository: skippedRepository, changes: scheduleChanges
		)
		#if MOCK
			notificationScheduler = MockNotificationScheduler()
		#else
			notificationScheduler = NotificationScheduler()
		#endif
		completionTrendService = CompletionTrendService()
		logManager = LogManager(services: [
			ConsoleService(subsystem: "com.jakubkociucki.cleaningapp", category: "Scheduling")
		])
		recurrenceCalculator = SchedulingRecurrenceCalculator()
		schedulingService = SchedulingService(
			recurrenceCalculator: recurrenceCalculator,
			monthlyRecoveryPlanner: SchedulingMonthlyRecoveryPlanner(monthlyPlanner: SchedulingMonthlyQuotaPlanner()),
			logManager: logManager,
			loadFreshStartDate: { try dailyLimitTransaction.fetchSettings()?.freshStartDate }
		)
		completionReconciliationCoordinator = CompletionReconciliationCoordinator(
			roomTaskManager: roomTaskManager, scheduledTaskManager: scheduledTaskManager,
			completedTaskManager: completedTaskManager, skippedTaskManager: skippedTaskManager,
			completionTransaction: completionTransaction, schedulingService: schedulingService,
			recurrenceCalculator: recurrenceCalculator
		)
		cleaningScheduleCoordinator = CleaningScheduleCoordinator(
			roomTaskManager: roomTaskManager,
			scheduledTaskManager: scheduledTaskManager,
			completedTaskManager: completedTaskManager,
			skippedTaskManager: skippedTaskManager,
			completionCoordinator: completionReconciliationCoordinator,
			skipTransaction: SkipTransactionManager(repository: MockSkipTransactionRepository(
				scheduledRepository: scheduledRepository,
				skippedRepository: skippedRepository
			), changes: scheduleChanges),
			schedulingService: schedulingService, recurrenceCalculator: recurrenceCalculator
		)
		onboardingState = OnboardingState(showOnboarding: true)
		onboardingFlowState = OnboardingFlowState()
	}
}
