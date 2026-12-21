// MARK: - SchedulingRecurrenceRuleProviding

@MainActor
protocol SchedulingRecurrenceRuleProviding {
    func rule(for frequency: Frequency) -> SchedulingFrequencyRule
}
