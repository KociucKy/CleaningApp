// MARK: - SchedulingMonthlyQuotaContext

@MainActor
struct SchedulingMonthlyQuotaContext {
    let input: SchedulingInput
    let horizon: SchedulingHorizon
    let preservedOccurrences: [ScheduledTask]
    let backlogOccurrences: [ScheduledTask]
    let deferredSources: [ScheduledTask]
    let urgentCandidates: [SchedulingCandidate]
    let urgentAllocations: [ScheduledCandidateAllocation]
    let recurrenceCalculator: SchedulingRecurrenceCalculator
}
