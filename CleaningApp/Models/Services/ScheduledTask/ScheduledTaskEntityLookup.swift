import Foundation
import SwiftData

// MARK: - ScheduledTaskEntityLookup

@MainActor
struct ScheduledTaskEntityLookup {
    private var entities: [UUID: [ScheduledTaskEntity]] = [:]
    private var insertedIDs = Set<UUID>()

    init(ids: [UUID], context: ModelContext) throws {
        let uniqueIDs = Array(Set(ids))
        for offset in stride(from: 0, to: uniqueIDs.count, by: 200) {
            let batch = Array(uniqueIDs[offset ..< min(offset + 200, uniqueIDs.count)])
            let descriptor = FetchDescriptor<ScheduledTaskEntity>(predicate: #Predicate { batch.contains($0.id) })
            for entity in try context.fetch(descriptor) {
                entities[entity.id, default: []].append(entity)
            }
        }
    }

    func matches(for id: UUID) -> [ScheduledTaskEntity] {
        entities[id] ?? []
    }

    mutating func reserveInsertion(for id: UUID) -> Bool {
        guard entities[id] == nil else { return false }
        return insertedIDs.insert(id).inserted
    }
}
