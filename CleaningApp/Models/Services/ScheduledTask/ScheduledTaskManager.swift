import Foundation

// MARK: - ScheduledTaskManager

@MainActor
final class ScheduledTaskManager {
    // MARK: - Properties

    private let repository: any ScheduledTaskRepository
    private let mapper: ScheduledTaskMapper
    private let changes: ScheduleChangeTracker?

    #if MOCK
    var mockRepository: MockScheduledTaskRepository? { repository as? MockScheduledTaskRepository }
    #endif

    // MARK: - Init

    init(
        repository: any ScheduledTaskRepository,
        mapper: ScheduledTaskMapper = ScheduledTaskMapper(),
        changes: ScheduleChangeTracker? = nil
    ) {
        self.repository = repository
        self.mapper = mapper
        self.changes = changes
    }

    // MARK: - Methods

    func fetchAll() throws -> [ScheduledTask] {
        let entities = try repository.fetchAll()
        return entities.map(mapper.toDomain)
    }

    func fetchPlanned(before endDate: Date) throws -> [ScheduledTask] {
        try repository.fetchPlanned(before: endDate).map(mapper.toDomain)
    }

    func fetchAll(from startDate: Date, through endDate: Date) throws -> [ScheduledTask] {
        let entities = try repository.fetchAll(from: startDate, through: endDate)
        return entities.map(mapper.toDomain)
    }

    func fetchAll(ids: [UUID], outsideStart startDate: Date, until endDate: Date) throws -> [ScheduledTask] {
        let uniqueIDs = Array(Set(ids))
        var result: [ScheduledTask] = []
        for offset in stride(from: 0, to: uniqueIDs.count, by: 200) {
            let batch = Array(uniqueIDs[offset ..< min(offset + 200, uniqueIDs.count)])
            result += try repository.fetchAll(ids: batch, outsideStart: startDate, until: endDate).map(mapper.toDomain)
        }
        return result.sorted { $0.scheduledDate < $1.scheduledDate }
    }

    func fetchAll(for taskId: UUID) throws -> [ScheduledTask] {
        let entities = try repository.fetchAll(for: taskId)
        return entities.map(mapper.toDomain)
    }

    func fetchActiveOccurrences(for taskId: UUID) throws -> [ScheduledTask] {
        try fetchAll(for: taskId).filter {
            $0.status == .planned || $0.status == .postponed
        }
    }

    func fetchSuccessors(for sourceOccurrenceId: UUID) throws -> [ScheduledTask] {
        try fetchAll().filter { $0.sourceOccurrenceId == sourceOccurrenceId }
    }

    func fetchSingle(for id: UUID) throws -> ScheduledTask? {
        guard let entity = try repository.fetchSingle(for: id) else {
            return nil
        }
        return mapper.toDomain(entity)
    }

    func save(_ item: ScheduledTask) throws {
        try repository.save(mapper.toEntity(item))
        changes?.didChange()
    }

    func update(_ item: ScheduledTask) throws {
        try repository.update(mapper.toEntity(item))
        changes?.didChange()
    }

    func delete(_ item: ScheduledTask) throws {
        try repository.delete(mapper.toEntity(item))
        changes?.didChange()
    }

    func apply(_ mutation: ScheduleMutation) throws {
        try repository.apply(
            updates: mutation.occurrencesToUpdate.map(mapper.toEntity),
            insertions: mutation.occurrencesToCreate.map(mapper.toEntity)
        )
        if !mutation.occurrencesToUpdate.isEmpty || !mutation.occurrencesToCreate.isEmpty {
            changes?.didChange()
        }
    }
}
