import Foundation
import SwiftData

// MARK: - ScheduledTaskRepository

@MainActor
protocol ScheduledTaskRepository {
    func fetchAll() throws -> [ScheduledTaskEntity]
    func fetchPlanned(before endDate: Date) throws -> [ScheduledTaskEntity]
    func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTaskEntity]
    func fetchAll(ids: [UUID], outsideStart startDate: Date, until endDate: Date) throws -> [ScheduledTaskEntity]
    func fetchAll(for taskId: UUID) throws -> [ScheduledTaskEntity]
    func fetchSingle(for id: UUID) throws -> ScheduledTaskEntity?
    func save(_ item: ScheduledTaskEntity) throws
    func update(_ item: ScheduledTaskEntity) throws
    func delete(_ item: ScheduledTaskEntity) throws
    func apply(updates: [ScheduledTaskEntity], insertions: [ScheduledTaskEntity]) throws
}

extension ScheduledTaskRepository {
    func fetchAll(ids: [UUID], outsideStart startDate: Date, until endDate: Date) throws -> [ScheduledTaskEntity] {
        let wanted = Set(ids)
        return try fetchAll().filter {
            wanted.contains($0.id) && ($0.scheduledDate < startDate || $0.scheduledDate >= endDate)
        }
    }
}

// MARK: - SwiftDataScheduledTaskRepository

@MainActor
final class SwiftDataScheduledTaskRepository: ScheduledTaskRepository {
    private enum BatchError: Error {
        case occurrenceNotFound
        case occurrenceAlreadyExists
    }
    // MARK: - Properties

    private let container: ModelContainer
    private var mainContext: ModelContext {
        container.mainContext
    }

    // MARK: - Init

    init(container: ModelContainer) {
        self.container = container
    }

    // MARK: - Methods

    func fetchAll() throws -> [ScheduledTaskEntity] {
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(
            sortBy: [SortDescriptor(\.scheduledDate)]
        )
        return try mainContext.fetch(descriptor)
    }

    func fetchPlanned(before endDate: Date) throws -> [ScheduledTaskEntity] {
        // The mapper treats unknown encoded statuses as planned.
        let completed = ScheduledTaskStatus.completed.rawValue
        let skipped = ScheduledTaskStatus.skipped.rawValue
        let postponed = ScheduledTaskStatus.postponed.rawValue
        let cancelled = ScheduledTaskStatus.cancelled.rawValue
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(
            predicate: #Predicate {
                $0.scheduledDate < endDate && $0.statusEncoded != completed && $0.statusEncoded != skipped
                    && $0.statusEncoded != postponed && $0.statusEncoded != cancelled
            },
            sortBy: [SortDescriptor(\.scheduledDate)]
        )
        return try mainContext.fetch(descriptor)
    }

    func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTaskEntity] {
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(
            predicate: #Predicate {
                $0.scheduledDate >= startDate && $0.scheduledDate <= endDate
            },
            sortBy: [SortDescriptor(\.scheduledDate)]
        )
        return try mainContext.fetch(descriptor)
    }

    func fetchAll(ids: [UUID], outsideStart startDate: Date, until endDate: Date) throws -> [ScheduledTaskEntity] {
        guard !ids.isEmpty else { return [] }
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(
            predicate: #Predicate {
                ids.contains($0.id) && ($0.scheduledDate < startDate || $0.scheduledDate >= endDate)
            },
            sortBy: [SortDescriptor(\.scheduledDate)]
        )
        return try mainContext.fetch(descriptor)
    }

    func fetchAll(for taskId: UUID) throws -> [ScheduledTaskEntity] {
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(
            predicate: #Predicate { $0.taskId == taskId },
            sortBy: [SortDescriptor(\.scheduledDate)]
        )
        return try mainContext.fetch(descriptor)
    }

    func fetchSingle(for id: UUID) throws -> ScheduledTaskEntity? {
        let descriptor = FetchDescriptor<ScheduledTaskEntity>(
            predicate: #Predicate { $0.id == id }
        )
        return try mainContext.fetch(descriptor).first
    }

    func save(_ item: ScheduledTaskEntity) throws {
        mainContext.insert(item)
        try mainContext.save()
    }

    func update(_ item: ScheduledTaskEntity) throws {
        guard let existingEntity = try fetchSingle(for: item.id) else {
            return
        }

        existingEntity.taskId = item.taskId
        existingEntity.scheduledDate = item.scheduledDate
        existingEntity.originalScheduledDate = item.originalScheduledDate
        existingEntity.statusEncoded = item.statusEncoded
        existingEntity.sourceOccurrenceId = item.sourceOccurrenceId
        existingEntity.createdAt = item.createdAt
        existingEntity.updatedAt = item.updatedAt

        try mainContext.save()
    }

    func delete(_ item: ScheduledTaskEntity) throws {
        guard let existingEntity = try fetchSingle(for: item.id) else {
            return
        }

        mainContext.delete(existingEntity)
        try mainContext.save()
    }

    func apply(updates: [ScheduledTaskEntity], insertions: [ScheduledTaskEntity]) throws {
        guard !mainContext.hasChanges else {
            throw CleaningScheduleCoordinatorError.pendingPersistenceChanges
        }
        do {
            try mainContext.transaction {
                var lookup = try ScheduledTaskEntityLookup(
                    ids: updates.map(\.id) + insertions.map(\.id), context: mainContext
                )
                for item in updates {
                    guard let existing = lookup.matches(for: item.id).first else {
                        throw BatchError.occurrenceNotFound
                    }
                    existing.taskId = item.taskId
                    existing.scheduledDate = item.scheduledDate
                    existing.originalScheduledDate = item.originalScheduledDate
                    existing.statusEncoded = item.statusEncoded
                    existing.sourceOccurrenceId = item.sourceOccurrenceId
                    existing.createdAt = item.createdAt
                    existing.updatedAt = item.updatedAt
                }
                for item in insertions {
                    guard lookup.reserveInsertion(for: item.id) else {
                        throw BatchError.occurrenceAlreadyExists
                    }
                    mainContext.insert(item)
                }
            }
        } catch {
            mainContext.rollback()
            throw error
        }
    }
}
